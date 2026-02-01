#!/bin/bash
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; BLUE='\033[0;34m'; NC='\033[0m'

echo -e "${BLUE}🚀 STARTING FACTORY...${NC}"

# Check Docker
if ! docker info > /dev/null 2>&1; then echo -e "${RED}❌ Docker OFF${NC}"; exit 1; fi

# ----------------------------
# AUTO-REGISTER SSL CERTS
# ----------------------------
TRAEFIK_CONF="traefik/dynamic_conf.yml"
NEEDS_RESTART=false

# Ensure config file structure exists
if [ ! -f "$TRAEFIK_CONF" ]; then
    mkdir -p traefik
    echo "tls:" > "$TRAEFIK_CONF"
    echo "  certificates:" >> "$TRAEFIK_CONF"
fi

# Validate content
if ! grep -q "certificates:" "$TRAEFIK_CONF"; then
    echo "tls:" > "$TRAEFIK_CONF"
    echo "  certificates:" >> "$TRAEFIK_CONF"
fi

# Scan certs and append to config if missing
for cert in certs/*-cert.pem; do
    if [ -f "$cert" ]; then
            NAME=$(basename "$cert" -cert.pem)
            if ! grep -q "${NAME}-cert.pem" "$TRAEFIK_CONF"; then
                echo -e "   Run: Adding SSL for ${NAME}..."
                echo "    - certFile: /etc/traefik/certs/${NAME}-cert.pem" >> "$TRAEFIK_CONF"
                echo "      keyFile: /etc/traefik/certs/${NAME}-key.pem" >> "$TRAEFIK_CONF"
                NEEDS_RESTART=true
            fi
        fi
    done

# Start Traefik (Core)
if [ -d "traefik" ]; then
    cd traefik 
    if [ "$NEEDS_RESTART" = true ]; then
        docker compose restart > /dev/null 2>&1
        echo -e "   - Traefik Core: ${GREEN}RELOADED (New Certs)${NC}"
    else
        docker compose up -d > /dev/null 2>&1
        echo -e "   - Traefik Core: ${GREEN}OK${NC}"
    fi
    cd ..
else
    echo -e "${RED}❌ Traefik folder not found!${NC}"
fi

# Collect Domains
HOSTS_ENTRIES="db.manage"
echo -e "${YELLOW}🔍 Scanning projects...${NC}"

for PROJECT in projects/*; do
    if [ -d "$PROJECT" ]; then
        cd "$PROJECT"
        # Check & Recover SSL
        source .env 2>/dev/null
        if [ ! -z "$DOMAIN_NAME" ] && [ ! -f "../../certs/${PROJECT_NAME}-cert.pem" ]; then
            echo -e "   ⚠️  Missing SSL for $PROJECT_NAME. Generating..."
            mkcert -cert-file "../../certs/${PROJECT_NAME}-cert.pem" -key-file "../../certs/${PROJECT_NAME}-key.pem" "$DOMAIN_NAME" "*.${DOMAIN_NAME}" > /dev/null 2>&1
            
            # Register in Traefik
             if [ -f "../../$TRAEFIK_CONF" ]; then
                echo "    - certFile: /etc/traefik/certs/${PROJECT_NAME}-cert.pem" >> "../../$TRAEFIK_CONF"
                echo "      keyFile: /etc/traefik/certs/${PROJECT_NAME}-key.pem" >> "../../$TRAEFIK_CONF"
                NEEDS_RESTART=true
            fi
        fi

        # Start Docker Containers
        docker compose up -d > /dev/null 2>&1
        
        # Read Domain
        if [ -f ".env" ]; then
            # Fix: Remove quotes and carriage returns from .env value
            DOM=$(grep "^DOMAIN_NAME=" .env | cut -d '=' -f2 | tr -d '"' | tr -d "'" | tr -d '\r')
            if [ ! -z "$DOM" ]; then
                HOSTS_ENTRIES+=" $DOM pma.$DOM"
                echo -e "   - $(basename "$PROJECT"): ${GREEN}$DOM${NC}"
            else
                echo -e "   - $(basename "$PROJECT"): ${GREEN}Running${NC} (No domain found)"
            fi
        fi
        cd ../..
    fi
done

# Restart Traefik if new certs were added
# Always Reload Traefik to ensure sync
echo -e "${YELLOW}🔄 Syncing Proxy...${NC}"
cd traefik && docker compose restart > /dev/null 2>&1 && cd ..
echo -e "   - Traefik Core: ${GREEN}SYNCED${NC}"

# Smart Hosts Update
echo -e "${BLUE}🔒 Checking /etc/hosts...${NC}"
# Check if any domain is missing
MISSING_DOMAINS=""
for DOM in $HOSTS_ENTRIES; do
    if ! grep -Eq "[[:space:]]$DOM([[:space:]]|$)" /etc/hosts; then
        MISSING_DOMAINS+="$DOM "
    fi
done

if [ ! -z "$MISSING_DOMAINS" ]; then
    echo -e "${YELLOW}🔒 Sudo access required to update /etc/hosts${NC}"
    sudo -v
    
    FAILED=0
    for DOM in $MISSING_DOMAINS; do
        # Ensure newline if needed
        if [ -n "$(tail -c 1 /etc/hosts)" ]; then printf "\n" | sudo tee -a /etc/hosts > /dev/null; fi
        
        # Try to write
        echo "127.0.0.1 $DOM" | sudo tee -a /etc/hosts > /dev/null
        
        # Verify
        if ! grep -q "$DOM" /etc/hosts; then
             FAILED=1
        else
             echo -e "   ➜ Added: $DOM"
        fi
    done

    if [ "$FAILED" == "1" ]; then
        echo -e "\n${RED}⚠️  Automatic update failed (File locked or Gas Mask active).${NC}"
        echo -e "${YELLOW}📋 PLEASE MANUALLY ADD THESE LINES TO GAS MASK / HOSTS:${NC}"
        echo -e "${BLUE}--------------------------------------------------${NC}"
        for DOM in $MISSING_DOMAINS; do
            echo "127.0.0.1 $DOM"
        done
        echo -e "${BLUE}--------------------------------------------------${NC}"
    else
        echo -e "${GREEN}✅ Hosts Updated.${NC}"
    fi
else
    echo -e "${GREEN}✅ Hosts already up to date.${NC}"
fi
