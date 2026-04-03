"""
Auto-remediation agent: receives BigPanda webhook alerts and executes fixes.
Maps alert types to remediation actions via MCP servers.
"""
from __future__ import annotations

import os
from typing import Any, Dict, Optional

import httpx
from fastapi import FastAPI, HTTPException
from loguru import logger
from pydantic import BaseModel

app = FastAPI(title="Auto-Remediation Agent", version="1.0.0")

K8S_MCP_URL = os.getenv("K8S_MCP_URL", "http://kubernetes-mcp:8001")

REMEDIATION_MAP: Dict[str, str] = {
    "CrashLoopBackOff":    "restart_pod",
    "OOMKilled":           "increase_memory_limit",
    "HighCPU":             "scale_deployment",
    "NodeNotReady":        "drain_node",
    "PVCPending":          "check_storage_class",
    "ServiceUnavailable":  "check_endpoints",
    "DeploymentFailed":    "rollback_deployment",
    "DiskPressure":        "clean_disk",
}

AUTO_REMEDIATE_SEVERITIES = {"critical", "high"}


class BigPandaAlert(BaseModel):
    """Incoming BigPanda alert payload."""
    incident_id: str
    alert_type: str
    host: str
    service: Optional[str] = None
    severity: str
    namespace: Optional[str] = "default"
    pod_name: Optional[str] = None
    deployment: Optional[str] = None
    tags: Dict[str, str] = {}
    description: str


class RemediationResult(BaseModel):
    """Result of a remediation action."""
    incident_id: str
    action: str
    status: str
    details: Dict[str, Any]
    escalated: bool = False


@app.post("/webhook/bigpanda", response_model=RemediationResult)
async def handle_alert(alert: BigPandaAlert) -> RemediationResult:
    """Receive BigPanda alert and trigger auto-remediation."""
    logger.info(f"Received alert: {alert.alert_type} severity={alert.severity} pod={alert.pod_name}")

    action = REMEDIATION_MAP.get(alert.alert_type)

    if not action:
        logger.warning(f"No remediation map entry for alert_type={alert.alert_type}")
        return RemediationResult(
            incident_id=alert.incident_id,
            action="none",
            status="no_action",
            details={"reason": f"Unknown alert type: {alert.alert_type}"},
            escalated=True,
        )

    if alert.severity not in AUTO_REMEDIATE_SEVERITIES:
        logger.info(f"Severity {alert.severity} below threshold — skipping auto-remediation")
        return RemediationResult(
            incident_id=alert.incident_id,
            action=action,
            status="skipped",
            details={"reason": f"Severity {alert.severity} not in auto-remediate list"},
            escalated=False,
        )

    try:
        result = await execute_remediation(action, alert)
        return RemediationResult(
            incident_id=alert.incident_id,
            action=action,
            status="success",
            details=result,
            escalated=False,
        )
    except Exception as e:
        logger.error(f"Remediation failed: {e}")
        return RemediationResult(
            incident_id=alert.incident_id,
            action=action,
            status="failed",
            details={"error": str(e)},
            escalated=True,
        )


async def execute_remediation(action: str, alert: BigPandaAlert) -> Dict[str, Any]:
    """Execute the remediation action via MCP server."""
    namespace = alert.namespace or alert.tags.get("kubernetes_namespace", "default")
    pod_name = alert.pod_name or alert.tags.get("pod_name", "")

    async with httpx.AsyncClient(timeout=30.0) as client:

        if action == "restart_pod" and pod_name:
            resp = await client.post(
                f"{K8S_MCP_URL}/tools/restart_pod",
                json={"namespace": namespace, "pod_name": pod_name},
            )
            resp.raise_for_status()
            logger.info(f"Restarted pod {pod_name} in {namespace}")
            return resp.json()

        elif action == "scale_deployment":
            deployment = alert.deployment or alert.tags.get("deployment", "")
            if not deployment:
                raise ValueError("Deployment name not found in alert tags")
            resp = await client.post(
                f"{K8S_MCP_URL}/tools/scale_deployment",
                json={"namespace": namespace, "deployment": deployment, "replicas": 3},
            )
            resp.raise_for_status()
            return resp.json()

        elif action == "check_endpoints":
            resp = await client.post(
                f"{K8S_MCP_URL}/tools/get_events",
                json={"namespace": namespace, "pod_name": ""},
            )
            resp.raise_for_status()
            return {"events_checked": True, "namespace": namespace}

        else:
            logger.warning(f"Action {action} not yet implemented — escalating")
            raise NotImplementedError(f"Action {action} requires manual intervention")


@app.get("/health")
def health() -> Dict[str, str]:
    return {"status": "ok", "service": "auto-remediation-agent"}


@app.get("/remediation-map")
def get_remediation_map() -> Dict[str, str]:
    """Return the current alert→action mapping."""
    return REMEDIATION_MAP


if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="0.0.0.0", port=8005)
