#!/bin/bash

# Configuration
# Get the absolute path to the script's directory for reliable cd
BASE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Define paths relative to the script directory
DATA_REL="./data"
OLLAMA_REL="$DATA_REL/ollama"
TEMPLATE_REL="$DATA_REL/openwebui"
SESSIONS_REL="./sessions"

# Ensure we are in the correct directory
cd "$BASE_DIR" || exit 1

# Ensure base directories exist
mkdir -p "$OLLAMA_REL"
mkdir -p "$TEMPLATE_REL"
mkdir -p "$SESSIONS_REL"

function show_help {
    echo "Usage: ./manager.sh [command]"
    echo ""
    echo "Commands:"
    echo "  template       Start the persistent template instance (Port 3000)"
    echo "  usage [port]   Start an ephemeral clone (Default Port: random)"
    echo "  pull [model]   Pull a model into the template instance"
    echo "  check-gpu      Verify GPU access inside the template"
    echo "  help           Show this help message"
}

function start_template {
    echo "Starting TEMPLATE instance..."
    echo "Models: $OLLAMA_REL"
    echo "Data:   $TEMPLATE_REL"
    echo "Port:   3000"
    
    export CONTAINER_PREFIX="template"
    export OLLAMA_VOLUME="$OLLAMA_REL"
    export OPENWEBUI_VOLUME="$TEMPLATE_REL"
    export WEB_PORT=3000
    export OLLAMA_PORT=11434

    docker compose -p ai-template up -d
    echo "Template running at http://localhost:3000"
}

function pull_model {
    MODEL_NAME=$1
    if [ -z "$MODEL_NAME" ]; then
        echo "Error: No model name provided."
        echo "Usage: ./manager.sh pull <model-name>"
        exit 1
    fi
    
    echo "Pulling model: $MODEL_NAME..."
    # Ensure template is running or accessible
    docker exec -it template-ollama ollama pull "$MODEL_NAME"
}

function check_gpu {
    echo "Checking GPU status in template-ollama..."
    docker exec -it template-ollama nvidia-smi
    
    if [ $? -eq 0 ]; then
        echo "SUCCESS: NVIDIA GPU is accessible."
    else
        echo "ERROR: nvidia-smi failed. Check your host drivers and Docker runtime."
    fi
}

function start_usage {
    # Generate a unique ID for this session
    SESSION_ID="session-$(date +%s)"
    
    # Determine Port (Default to random 8000-9000 if not provided)
    PORT=${1:-$((8000 + RANDOM % 1000))}
    
    # Create temp session dir
    SESSION_DIR="$SESSIONS_REL/$SESSION_ID"
    mkdir -p "$SESSION_DIR"
    
    echo "Starting USAGE instance ($SESSION_ID)..."
    echo "Models: $OLLAMA_REL (Shared)"
    echo "Data:   $SESSION_DIR (Ephemeral)"
    echo "Port:   $PORT"

    # Clone the template configuration if it exists
    # This preserves admin accounts/settings but makes chats ephemeral
    if [ -d "$TEMPLATE_REL" ] && [ "$(ls -A $TEMPLATE_REL)" ]; then
        echo "Cloning template configuration..."
        cp -r "$TEMPLATE_REL/." "$SESSION_DIR/"
    fi

    export CONTAINER_PREFIX="$SESSION_ID"
    export OLLAMA_VOLUME="$OLLAMA_REL"
    export OPENWEBUI_VOLUME="$SESSION_DIR"
    export WEB_PORT=$PORT
    # Assign a random/dynamic port for Ollama to avoid conflicts
    export OLLAMA_PORT=$((11435 + RANDOM % 1000))

    # Trap Ctrl+C (SIGINT) to clean up
    trap "cleanup $SESSION_ID $SESSION_DIR" SIGINT SIGTERM EXIT

    docker compose -p "$SESSION_ID" up

    # When docker compose exits (after Ctrl+C), cleanup runs via trap
}

function cleanup {
    SESSION_ID=$1
    TEMP_DATA=$2
    
    echo ""
    echo "Stopping session $SESSION_ID..."
    docker compose -p "$SESSION_ID" down
    
    echo "Cleaning up data..."
    # Safety check: ensure TEMP_DATA contains 'sessions' before deleting
    if [[ "$TEMP_DATA" == *"/sessions/"* ]]; then
        rm -rf "$TEMP_DATA"
        echo "Session data deleted."
    else
        echo "Warning: Temporary path looked suspicious ($TEMP_DATA), skipping auto-delete."
    fi
}

# Main Logic
case "$1" in
    template)
        start_template
        ;;
    pull)
        pull_model "$2"
        ;;
    check-gpu)
        check_gpu
        ;;
    usage)
        start_usage "$2"
        ;;
    *)
        show_help
        ;;
esac
