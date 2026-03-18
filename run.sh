#!/bin/bash

echo "========================================"
echo " Booting up the Voice Robot..."
echo "========================================"

# Get the folder the script is currently running from
BASE_DIR="$PWD"

# 1. Start the Llama Server in the background (&)
echo " Starting Llama Server (Qwen 0.5B)..."
"$BASE_DIR/llama.cpp/build/bin/llama-server" \
    -m "$BASE_DIR/llama.cpp/models/qwen2.5-0.5b-instruct-q8_0.gguf" \
    -c 1024 \
    -t 4 \
    --host 127.0.0.1 \
    --port 8080 > "$BASE_DIR/llama.log" 2>&1 &
LLAMA_PID=$!

# Give the LLM a couple of seconds to load into RAM before starting the web app
sleep 3

# 2. Start the Flask Web App in the background (&)
echo " Starting Flask Web Server..."
source "$BASE_DIR/venv/bin/activate"
python3 "$BASE_DIR/app.py" > "$BASE_DIR/flask.log" 2>&1 &
FLASK_PID=$!

echo "========================================"
echo " System Online!"
echo " Llama Server PID: $LLAMA_PID"
echo " Flask Server PID: $FLASK_PID"
echo " Open your browser to: http://localhost:5000"
echo " Press [Ctrl+C] to safely shut down everything."
echo "========================================"

# 3. The Magic Trap: Catch Ctrl+C and kill both background processes gracefully
trap "echo -e '\n🛑 Shutting down Robot...'; kill $LLAMA_PID $FLASK_PID; exit 0" SIGINT SIGTERM

# Keep the script running and wait for user to press Ctrl+C
wait $LLAMA_PID $FLASK_PID
