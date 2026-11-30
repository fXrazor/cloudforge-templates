# Microsoft Sentinel Security Operations

A Sentinel workspace with connectors, detections, hunting queries, watchlists, automation and policies that put the monitoring agent on every machine.

**Level:** Advanced · **Resources declared:** 44 · **Provider:** azure

## What it builds

A resource group and a Log Analytics workspace (local authentication off) onboarded to Microsoft Sentinel; subscription activity and workspace audit logs; Microsoft Threat Intelligence and Defender for Cloud connectors, plus an optional Entra ID connector; a data collection endpoint and rules for Windows security events and Linux syslog; subscription policy assignments that install Azure Monitor Agent and link machines to those rules, with the role assignments and remediation tasks they need; optional Defender plans and security contact; trusted IP and VIP watchlists; Fusion and Defender incident rules; seven scheduled KQL detections (Owner role granted, mass deletion, logging removed, policy exemptions, Key Vault deletion, NSG opened to the internet, Windows log cleared, brute force, Linux sudo failures); three hunting queries; two automation rules; a SOC workbook; and alerts when ingestion stops or spikes.

## Why this level

Advanced: a security operations platform for a whole subscription, combining logging, detection engineering, automation and governance. It declares 44 resources.

## Well-Architected considerations

Security: detections mapped to MITRE ATT&CK tactics, VIP escalation, agents enforced by policy. Operational excellence: everything is code, including detections and hunting queries; health alerts tell you when the SOC goes blind. Cost optimisation: an optional daily cap and an ingestion spike alert.

## Cost and cleanup

Pay-as-you-go Sentinel plus Log Analytics is roughly $5 per GB. A small estate sending a few GB a day costs $10-20 a day. Commitment tiers are cheaper above 100 GB a day.

## Prerequisites and permissions

Owner on the subscription (role assignments for the policy identities), and Microsoft Sentinel Contributor. The built-in policy initiative IDs are Microsoft's; check them with az policy set-definition show --name <id> if your cloud differs.

## Values you need

Nothing is required. Every field starts with a default that works, so you can create this template as it is and change values later in terraform.tfvars.

## Source

[Microsoft Sentinel overview](https://learn.microsoft.com/en-us/azure/sentinel/overview) · [Azure Monitor Agent policies](https://learn.microsoft.com/en-us/azure/azure-monitor/agents/azure-monitor-agent-policy) · [Sentinel automation rules](https://learn.microsoft.com/en-us/azure/sentinel/automate-incident-handling-with-automation-rules)
