#!/bin/bash
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
echo "🚀 Starting Backup Manager..."
exec "$SCRIPT_DIR/deployments/scripts/manager.sh"
