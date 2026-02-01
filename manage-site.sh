#!/bin/bash
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; BLUE='\033[0;34m'; NC='\033[0m'
SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" &> /dev/null && pwd )"
PROJECTS_DIR="$SCRIPT_DIR/projects"
TEMPLATES_DIR="$SCRIPT_DIR/templates"

clear
echo -e "${BLUE}🔧 Site Manager${NC}"
echo "-----------------------------------"
i=1
PROJECTS=()
for d in $PROJECTS_DIR/*; do
    if [ -d "$d" ]; then
        NAME=$(basename "$d")
        PROJECTS+=("$NAME")
        echo "$i) $NAME"
        ((i++))
    fi
done

if [ ${#PROJECTS[@]} -eq 0 ]; then
    echo -e "${RED}No projects found.${NC}"
    exit 0
fi

read -p "Select Project [1-${#PROJECTS[@]}]: " P_OPT
INDEX=$((P_OPT-1))
PROJECT_NAME=${PROJECTS[$INDEX]}
[ -z "$PROJECT_NAME" ] && exit 1

WORKDIR="$PROJECTS_DIR/$PROJECT_NAME"
cd "$WORKDIR"

echo -e "\nManaging: ${GREEN}$PROJECT_NAME${NC}"
echo "1) Enable Redis"
echo "2) Disable Redis"
echo "3) Manage PHP Extensions"
echo "4) Change PHP Version"
echo "5) Change Database Version"
echo "6) Restart Container"
echo "7) 🗑️  DELETE PROJECT"
read -p "Select Action: " ACT

case $ACT in
    1)
        if [ -f "docker-compose.override.yml" ]; then
             echo -e "${YELLOW}Override file already exists.${NC}"
        else
             cp "$TEMPLATES_DIR/redis.yml" docker-compose.override.yml
             docker compose up -d --remove-orphans
             echo -e "${GREEN}✅ Redis Enabled!${NC}"
        fi
        ;;
    2)
        if [ -f "docker-compose.override.yml" ]; then
             rm docker-compose.override.yml
             docker compose up -d --remove-orphans
             echo -e "${GREEN}✅ Redis Disabled!${NC}"
        else
             echo -e "${YELLOW}Redis is not enabled (no override file).${NC}"
        fi
        ;;
    3)
        echo -e "${YELLOW}Current Extensions:${NC}"
        grep "^EXTRA_EXTENSIONS=" .env | cut -d '=' -f2
        
        echo -e "\nEnter NEW list of extensions (space separated)."
        echo "Example: imagick soap mongodb"
        echo "Leave empty to keep current."
        read -p "Extensions: " NEW_EXTS
        
        if [ ! -z "$NEW_EXTS" ]; then
            # Escape specially for sed
            escaped_exts=$(printf '%s\n' "$NEW_EXTS" | sed -e 's/[\/&]/\\&/g')
            
            if [[ "$OSTYPE" == "darwin"* ]]; then
                 sed -i '' "s/^EXTRA_EXTENSIONS=.*/EXTRA_EXTENSIONS=\"$escaped_exts\"/" .env
            else
                 sed -i "s/^EXTRA_EXTENSIONS=.*/EXTRA_EXTENSIONS=\"$escaped_exts\"/" .env
            fi
            
            echo -e "${BLUE}🔨 Rebuilding container (this may take time)...${NC}"
            docker compose up -d --build
            echo -e "${GREEN}✅ Extensions Updated!${NC}"
        else
            echo "Cancelled."
        fi
        ;;
    4)
        echo -e "${YELLOW}Current PHP Version:${NC}"
        grep "^PHP_VERSION=" .env | cut -d '=' -f2 | tr -d '"'
        
        echo "Available: 7.4, 8.0, 8.1, 8.2, 8.3"
        read -p "Enter New Version: " NEW_PHP
        
        if [[ ! "$NEW_PHP" =~ ^[0-9]+\.[0-9]+$ ]]; then
             echo -e "${RED}❌ Invalid format. Use X.Y (e.g. 8.2)${NC}"
        else
             if [[ "$OSTYPE" == "darwin"* ]]; then
                 sed -i '' "s/^PHP_VERSION=.*/PHP_VERSION=\"$NEW_PHP\"/" .env
            else
                 sed -i "s/^PHP_VERSION=.*/PHP_VERSION=\"$NEW_PHP\"/" .env
            fi
            echo -e "${BLUE}🔨 Rebuilding PHP container...${NC}"
            docker compose up -d --build
            echo -e "${GREEN}✅ PHP Version Updated!${NC}"
        fi
        ;;
    5)
        echo -e "${YELLOW}Current DB Image:${NC}"
        grep "^DB_IMAGE_TAG=" .env | cut -d '=' -f2 | tr -d '"'
        
        echo "1) MySQL 8.0"
        echo "2) MySQL 5.7"
        echo "3) MariaDB 10.6"
        read -p "Select New DB [1-3]: " DB_OPT
        case $DB_OPT in 2) NEW_TAG="mysql:5.7";; 3) NEW_TAG="mariadb:10.6";; *) NEW_TAG="mysql:8.0";; esac
        
        echo -e "${YELLOW}⚠️  WARNING: Switching DB versions (especially downgrading) might corrupt existing data.${NC}"
        read -p "Are you sure? (y/n): " CONFIRM
        if [[ "$CONFIRM" =~ ^[Yy]$ ]]; then
             if [[ "$OSTYPE" == "darwin"* ]]; then
                 sed -i '' "s/^DB_IMAGE_TAG=.*/DB_IMAGE_TAG=\"$NEW_TAG\"/" .env
            else
                 sed -i "s/^DB_IMAGE_TAG=.*/DB_IMAGE_TAG=\"$NEW_TAG\"/" .env
            fi
            echo -e "${BLUE}🔄 Recreating DB container...${NC}"
            docker compose up -d
            echo -e "${GREEN}✅ Database Updated!${NC}"
        else
            echo "Cancelled."
        fi
        ;;
    6)
        docker compose restart
        echo -e "${GREEN}✅ Restarted.${NC}"
        ;;
    7)
        echo -e "${RED}⚠️  DANGER ZONE: THIS WILL DELETE EVERYTHING FOR '$PROJECT_NAME' (Files, DB, Configs).${NC}"
        read -p "Type 'DELETE' to confirm: " CONFIRM
        if [ "$CONFIRM" == "DELETE" ]; then
            echo -e "${BLUE}🛑 Stopping containers...${NC}"
            docker compose down -v --rmi local
            
            echo -e "${BLUE}🧹 Cleaning up Traefik config...${NC}"
            TRAEFIK_CONF="../../traefik/dynamic_conf.yml"
            if [ -f "$TRAEFIK_CONF" ]; then
                # Remove config lines for this project (approximate match)
                if [[ "$OSTYPE" == "darwin"* ]]; then
                     sed -i '' "/${PROJECT_NAME}/d" "$TRAEFIK_CONF"
                else
                     sed -i "/${PROJECT_NAME}/d" "$TRAEFIK_CONF"
                fi
            fi
            
            echo -e "${BLUE}🗑️  Removing project files...${NC}"
            cd ..
            rm -rf "$PROJECT_NAME"
            
            echo -e "${GREEN}✅ Project '$PROJECT_NAME' successfully deleted!${NC}"
            echo -e "${YELLOW}ℹ️  Note: You may need to manually remove entries from /etc/hosts via Gas Mask.${NC}"
            
            # Helper to reload Traefik
            cd ../traefik && docker compose restart > /dev/null 2>&1
        else
            echo "Cancelled."
        fi
        ;;
esac
