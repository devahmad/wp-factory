#!/bin/bash
echo "🛑 STOPPING FACTORY..."
for PROJECT in projects/*; do [ -d "$PROJECT" ] && cd "$PROJECT" && docker compose stop > /dev/null 2>&1 && cd ../..; done
cd traefik && docker compose stop > /dev/null 2>&1 && cd ..
echo "✅ All stopped."
