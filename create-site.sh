#!/bin/bash
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; BLUE='\033[0;34m'; NC='\033[0m'
SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" &> /dev/null && pwd )"
TRAEFIK_CONF="$SCRIPT_DIR/traefik/dynamic_conf.yml"
TEMPLATES_DIR="$SCRIPT_DIR/templates"
CERTS_DIR="$SCRIPT_DIR/certs"
PROJECTS_DIR="$SCRIPT_DIR/projects"
GIT_CONFIG_FILE="$SCRIPT_DIR/git.env"
INSTALL_MODE="local"

separator() { echo -e "${BLUE}------------------------------------------------------${NC}"; }
clear; separator; echo -e "${BLUE}🏗️   WP FACTORY: ULTIMATE EDITION${NC}"; separator
if [[ "$INSTALL_MODE" == "prod" ]]; then echo -e "${YELLOW}⚠️  Mode: PRODUCTION (Public SSL will be generated)${NC}"; else echo -e "${GREEN}💻 Mode: LOCAL (Self-signed SSL)${NC}"; fi
separator

! docker info > /dev/null 2>&1 && echo -e "${RED}❌ Docker OFF${NC}" && exit 1
! docker network ls | grep -q "web_proxy" && docker network create web_proxy > /dev/null

# Start with clean variables
PROJECT_NAME=""
DOMAIN_NAME=""
while [[ -z "$PROJECT_NAME" ]]; do read -p "📂 Project Name: " PROJECT_NAME; done
PROJECT_NAME=${PROJECT_NAME// /} # Remove spaces

while [[ -z "$DOMAIN_NAME" ]]; do read -p "🌐 Domain Name: " DOMAIN_NAME; done
DOMAIN_NAME=${DOMAIN_NAME// /} # Remove spaces

separator
read -p "🐙 Connect Git? (y/n) [y]: " SETUP_GIT; SETUP_GIT=${SETUP_GIT:-y}
if [[ "$SETUP_GIT" =~ ^[Yy]$ ]]; then
    # Load defaults if exist
    if [ -f "$GIT_CONFIG_FILE" ]; then source "$GIT_CONFIG_FILE"; fi
    
    USE_DEFAULT="n"
    if [ ! -z "$GIT_TOKEN" ]; then
        echo -e "   👤 Default Git Account: ${GREEN}$GIT_USERNAME${NC}"
        read -p "   Use this account? (y/n) [y]: " OPT
        OPT=${OPT:-y}
        if [[ "$OPT" =~ ^[Yy]$ ]]; then USE_DEFAULT="y"; fi
    fi

    if [ "$USE_DEFAULT" == "n" ]; then
        echo -e "   📝 Enter New Git Credentials:"
        read -p "   GitHub(1)/GitLab(2) [1]: " G_OPT
        [[ "$G_OPT" == "2" ]] && GIT_PROVIDER="gitlab" || GIT_PROVIDER="github"
        read -p "   User: " GIT_USERNAME
        read -p "   Token: " GIT_TOKEN
        read -p "   Email: " GIT_EMAIL
        
        read -p "   💾 Save as default for future projects? (y/n) [y]: " SAVE_DEF
        SAVE_DEF=${SAVE_DEF:-y}
        
        if [[ "$SAVE_DEF" =~ ^[Yy]$ ]]; then
            echo "GIT_PROVIDER=$GIT_PROVIDER" > "$GIT_CONFIG_FILE"
            echo "GIT_USERNAME=$GIT_USERNAME" >> "$GIT_CONFIG_FILE"
            echo "GIT_TOKEN=$GIT_TOKEN" >> "$GIT_CONFIG_FILE"
            echo "GIT_EMAIL=$GIT_EMAIL" >> "$GIT_CONFIG_FILE" 
            echo -e "   ✅ Saved as global default."
        fi
    fi
fi

# --- DYNAMIC FETCH ---
separator
echo -e "${YELLOW}🐘 Fetching PHP Versions from Docker Hub...${NC}"
# Fetch tags -> filter php+apache -> extract X.Y -> sort
AVAILABLE_VERSIONS=$(curl -s --max-time 5 "https://hub.docker.com/v2/repositories/library/wordpress/tags/?page_size=100" | \
grep -o '"name": *"[^"]*"' | grep "php" | grep "apache" | \
sed 's/"name": "//;s/"//' | sed -n 's/.*php\([0-9]\.[0-9]\)-apache.*/\1/p' | sort -ru)

if [ -z "$AVAILABLE_VERSIONS" ]; then
    echo -e "${RED}⚠️  Offline Mode. Using static list.${NC}"
    VERSIONS=("8.3" "8.2" "8.1" "8.0" "7.4" "7.2")
else
    VERSIONS=($AVAILABLE_VERSIONS)
    echo -e "${GREEN}✅ Live versions fetched!${NC}"
fi

echo "   Select PHP Version:"
i=1
for val in "${VERSIONS[@]}"; do echo "   $i) PHP $val"; ((i++)); done
read -p "   Select [1-${#VERSIONS[@]}] (Default: 1): " PHP_OPT
PHP_OPT=${PHP_OPT:-1}
# Input validation
if ! [[ "$PHP_OPT" =~ ^[0-9]+$ ]]; then PHP_OPT=1; fi
INDEX=$((PHP_OPT-1))
if [ "$INDEX" -lt 0 ] || [ "$INDEX" -ge "${#VERSIONS[@]}" ]; then INDEX=0; fi
P_VER=${VERSIONS[$INDEX]}
echo -e "   👉 Selected: ${GREEN}PHP $P_VER${NC}"

# --- DB SELECTION ---
separator
echo -e "${YELLOW}🐬 Select Database:${NC}"
echo "   1) MySQL 8.0 (Latest)"
echo "   2) MySQL 5.7 (Legacy)"
echo "   3) MariaDB 10.6"
read -p "   Select [1-3]: " DB_OPT
DB_OPT=${DB_OPT// /}
case $DB_OPT in 2) DB_IMG="mysql:5.7";; 3) DB_IMG="mariadb:10.6";; *) DB_IMG="mysql:8.0";; esac

echo -e "${YELLOW}🖥️  Architecture:${NC}"
echo "   1) Intel/AMD"
echo "   2) Apple Silicon"
read -p "   Select [1-2]: " ARCH_OPT
ARCH_OPT=${ARCH_OPT// /}
case $ARCH_OPT in 2) ION_ARCH="aarch64";; *) ION_ARCH="x86-64";; esac

separator
read -p "   Redis? (y/n) [n]: " R_OPT
[[ "$R_OPT" =~ ^[Yy]$ ]] && EXTS="redis" || EXTS=""
read -p "   Extra Extensions: " U_EXTS

if [[ "$INSTALL_MODE" == "local" ]]; then
    mkdir -p "$CERTS_DIR"
    mkcert -key-file "$CERTS_DIR/${PROJECT_NAME}-key.pem" -cert-file "$CERTS_DIR/${PROJECT_NAME}-cert.pem" "$DOMAIN_NAME" "*.$DOMAIN_NAME" "pma.$DOMAIN_NAME" > /dev/null 2>&1
    if [ ! -f "$TRAEFIK_CONF" ]; then
        echo "tls:" > "$TRAEFIK_CONF"
        echo "  certificates:" >> "$TRAEFIK_CONF"
    else
        # Ensure 'certificates:' key exists if file exists but is empty/partial
        if ! grep -q "certificates:" "$TRAEFIK_CONF"; then
             echo "tls:" > "$TRAEFIK_CONF"
             echo "  certificates:" >> "$TRAEFIK_CONF"
        fi
    fi
    
    # Append if not exists
    if ! grep -q "${PROJECT_NAME}-cert.pem" "$TRAEFIK_CONF"; then
        echo "    - certFile: /etc/traefik/certs/${PROJECT_NAME}-cert.pem" >> "$TRAEFIK_CONF"
        echo "      keyFile: /etc/traefik/certs/${PROJECT_NAME}-key.pem" >> "$TRAEFIK_CONF"

    fi
    # Local SSL: Just TLS=true
    SSL_LABEL="- \"traefik.http.routers.${PROJECT_NAME}-secure.tls=true\""
else
    # Production: TLS=true AND CertResolver
    SSL_LABEL="- \"traefik.http.routers.${PROJECT_NAME}-secure.tls=true\"\n      - \"traefik.http.routers.${PROJECT_NAME}-secure.tls.certresolver=myresolver\""
fi

separator
echo -e "${BLUE}🚀 Building (Full Access Mode)...${NC}"
mkdir -p "$PROJECTS_DIR/$PROJECT_NAME"
cd "$PROJECTS_DIR/$PROJECT_NAME"
cp "$TEMPLATES_DIR/docker-compose.yml" .
# Inject SSL Label (Force Replace Placeholder)
# Note: We use a delimiter like | to avoid slashes conflict
# Inject SSL Label (Robust AWK method)
awk -v label="$SSL_LABEL" '{sub(/__SSL_LABEL__/, label); print}' docker-compose.yml > docker-compose.tmp && mv docker-compose.tmp docker-compose.yml

# Add Redis Module if requested
if [[ "$R_OPT" =~ ^[Yy]$ ]]; then
    cp "$TEMPLATES_DIR/redis.yml" docker-compose.override.yml
    echo -e "${GREEN}   + Redis Module Enabled${NC}"
fi


cat <<ENV > .env
PROJECT_NAME="${PROJECT_NAME//\"/}"
DOMAIN_NAME="${DOMAIN_NAME//\"/}"
PHP_VERSION="${P_VER//\"/}"
DB_IMAGE_TAG="${DB_IMG//\"/}"
IONCUBE_ARCH="${ION_ARCH//\"/}"
EXTRA_EXTENSIONS="${EXTS//\"/} ${U_EXTS//\"/}"
DB_NAME=wordpress
DB_USER=user
DB_PASS=password
DB_ROOT_PASS=root
WORDPRESS_CONFIG_EXTRA=""
ENV




docker compose up -d --build

# [PERFORMANCE] Inject .htaccess Caching Rules (Post-Start)
echo "⏳ Waiting for WordPress to initialize..."
mkdir -p public_html
HT_FILE="public_html/.htaccess"
# Wait for WordPress to touch files (max 10s)
for i in {1..10}; do
    if [ -f "$HT_FILE" ]; then break; fi
    sleep 1
done
if [ ! -f "$HT_FILE" ]; then touch "$HT_FILE"; fi

# Prepend Caching Rules if not present
if ! grep -q "Factory Caching" "$HT_FILE"; then
    cat <<HTACCESS | cat - "$HT_FILE" > temp && mv temp "$HT_FILE"
# BEGIN Factory Caching
<IfModule mod_expires.c>
    ExpiresActive On
    ExpiresByType image/jpg "access plus 1 year"
    ExpiresByType image/jpeg "access plus 1 year"
    ExpiresByType image/gif "access plus 1 year"
    ExpiresByType image/png "access plus 1 year"
    ExpiresByType text/css "access plus 1 month"
    ExpiresByType application/pdf "access plus 1 month"
    ExpiresByType text/javascript "access plus 1 month"
    ExpiresByType application/javascript "access plus 1 month"
    ExpiresByType application/x-javascript "access plus 1 month"
    ExpiresByType image/x-icon "access plus 1 year"
    ExpiresDefault "access plus 2 days"
</IfModule>
<IfModule mod_headers.c>
    <FilesMatch "\.(js|css|xml|gz|html)$">
        Header append Vary: Accept-Encoding
    </FilesMatch>
</IfModule>
# END Factory Caching

HTACCESS
    echo -e "${GREEN}   + Optimized .htaccess headers${NC}"
fi

# [LOCAL FIX] Create MU-Plugin to disable SSL verify for Loopback
if [[ "$INSTALL_MODE" == "local" ]]; then
    mkdir -p public_html/wp-content/mu-plugins
    cat <<PHP > public_html/wp-content/mu-plugins/ssl-fix.php
<?php
/**
 * Plugin Name: SSL Local Fix
 * Description: Fixes cURL error 60 (SSL certificate problem) in local environment.
 */
add_filter('https_ssl_verify', '__return_false');
add_filter('https_local_ssl_verify', '__return_false');
PHP
fi

if [[ "$SETUP_GIT" =~ ^[Yy]$ ]] && [ ! -z "$GIT_TOKEN" ]; then
    cat <<IGNORE > .gitignore
.env
git.env
db_data/
public_html/wp-content/uploads/
*.log
.DS_Store
IGNORE
    git init > /dev/null
    git config user.name "$GIT_USERNAME"
    git config user.email "$GIT_EMAIL"
    git add .
    git commit -m "Init: $PROJECT_NAME" > /dev/null
    REPO="$PROJECT_NAME"
    if [ "$GIT_PROVIDER" == "github" ]; then
        curl -s -H "Authorization: token $GIT_TOKEN" -d '{"name":"'$REPO'", "private": true}' https://api.github.com/user/repos > /dev/null
        REMOTE="https://$GIT_TOKEN@github.com/$GIT_USERNAME/$REPO.git"
    else
        curl -s --header "Private-Token: $GIT_TOKEN" -d "name=$REPO&visibility=private" https://gitlab.com/api/v4/projects > /dev/null
        REMOTE="https://oauth2:$GIT_TOKEN@gitlab.com/$GIT_USERNAME/$REPO.git"
    fi
    git remote add origin "$REMOTE"
    git branch -M main
    git push -u origin main > /dev/null 2>&1
    
    # Save Local Git ENV for reference/tools
    echo "GIT_PROVIDER=$GIT_PROVIDER" > git.env
    echo "GIT_USERNAME=$GIT_USERNAME" >> git.env
    echo "GIT_TOKEN=$GIT_TOKEN" >> git.env
    echo "GIT_EMAIL=$GIT_EMAIL" >> git.env
fi

separator
echo -e "${GREEN}🎉 DONE!${NC}"
echo -e "🌍 Web: https://$DOMAIN_NAME (PHP $P_VER)"
echo -e "📂 Files: projects/$PROJECT_NAME/public_html"
separator

# Reload Traefik to pick up new Certs
if [[ "$INSTALL_MODE" == "local" ]]; then
    echo -e "${YELLOW}🔄 Reloading Traefik...${NC}"
    cd "$SCRIPT_DIR/traefik" && docker compose restart > /dev/null 2>&1
    echo -e "${GREEN}✅ Traefik Reloaded.${NC}"
fi
