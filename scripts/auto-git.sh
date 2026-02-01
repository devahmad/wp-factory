#!/bin/bash
PROJECT_NAME=$1
MODE=$2
GREEN='\033[0;32m'; YELLOW='\033[1;33m'; NC='\033[0m'

SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" &> /dev/null && pwd )"
PROJECT_DIR="$SCRIPT_DIR/../projects/$PROJECT_NAME"

if [ -z "$PROJECT_NAME" ]; then
    echo "Usage: ./auto-git.sh <project_name> [--watch]"
    exit 1
fi
if [ ! -d "$PROJECT_DIR" ]; then
    echo "❌ Error: Project directory not found: projects/$PROJECT_NAME"
    exit 1
fi

cd "$PROJECT_DIR" || exit

git_push() {
    # Pull latest changes first
    git pull origin main --rebase > /dev/null 2>&1

    if [[ -n $(git status --porcelain) ]]; then
        echo -e "${YELLOW}📝 Changes detected. Committing...${NC}"
        
        # Generate descriptive commit message
        CHANGED_FILES=$(git status --porcelain | awk '{print $2}' | paste -sd "," - | cut -c 1-50)
        [ ${#CHANGED_FILES} -ge 50 ] && CHANGED_FILES="$CHANGED_FILES..."
        MSG="Auto-Sync: $CHANGED_FILES [$(date +'%H:%M')]"
        
        git add .
        git commit -m "$MSG" > /dev/null
        
        if git push origin main; then
            echo -e "${GREEN}✅ Pushed to Git.${NC}"
        else
            echo -e "${RED}❌ Push failed. Manual intervention required (Conflict?).${NC}"
        fi
    else
        # Push anyway just in case we committed but failed to push last time
        git push origin main > /dev/null 2>&1
        echo -e "${GREEN}✨ Synced.${NC}"
    fi
}

echo "👁️  Git Sync: $PROJECT_NAME"

if [[ "$MODE" == "--watch" ]]; then
    echo "🔄 Watching for changes (Every 10s)... (Press Ctrl+C to stop)"
    while true; do
        git_push
        sleep 10
    done
elif [[ "$MODE" == "--background" ]]; then
    nohup $0 "$PROJECT_NAME" --watch > "$PROJECT_DIR/git-watch.log" 2>&1 &
    echo -e "${GREEN}✅ Auto-Git started in background for $PROJECT_NAME.${NC}"
    echo "   Logs: projects/$PROJECT_NAME/git-watch.log"
else
    git_push
fi
