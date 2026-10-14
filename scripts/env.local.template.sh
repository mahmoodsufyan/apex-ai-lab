# env.local.template.sh - Declarative local configuration template for APEX AI Lab
#
# Copy this file to: scripts/env.local.sh
# Note: scripts/env.local.sh is ignored by Git in .gitignore and must never be committed.
#
# Security and Governance Notice (SCR-001):
# - This file is parsed strictly as declarative data (Data Only). It is NEVER executed.
# - Do NOT place shell functions, executable code, backticks, $(), or source statements here.
# - Mandatory syntax: KEY="VALUE" (Double quotes are mandatory around values).
# - Comments are permitted only on separate lines beginning with '#'.
# - Permitted keys:
#     SQLCL_CONNECTION : Saved SQLcl connection name or EZConnect descriptor
#     APEX_WORKSPACE   : Oracle APEX workspace name (alphanumeric/underscore, max 128 chars)
#     APEX_APP_ID      : Numeric application identifier (digits only, e.g. 100)

SQLCL_CONNECTION="apexlab"
APEX_WORKSPACE="APEXLAB"
APEX_APP_ID="100"
