#!/bin/bash

# Exit immediately if a command fails
set -e

BASE_DIR="$PWD"

echo "========================================"
echo "🤖 Starting Smart Voice Robot Installation"
echo "📂 Target Directory: $BASE_DIR"
echo "========================================"

echo "📦 1. Checking System Dependencies..."
# apt-get is smart enough to skip already-installed packages quickly
sudo apt update -yqq
sudo apt install -y build-essential cmake git ffmpeg python3-venv python3-pip wget tar

echo "2. Checking llama.cpp..."
if [ ! -f "$BASE_DIR/llama.cpp/build/bin/llama-server" ]; then
    echo "   -> Building llama.cpp from scratch..."
    if [ ! -d "$BASE_DIR/llama.cpp" ]; then
        git clone https://github.com/ggerganov/llama.cpp
    fi
    cd "$BASE_DIR/llama.cpp"
    cmake -B build
    cmake --build build --config Release
    cd "$BASE_DIR"
else
    echo "    llama.cpp is already built. Skipping."
fi

echo "   -> Checking Qwen 2.5 Model..."
mkdir -p "$BASE_DIR/llama.cpp/models"
if [ ! -f "$BASE_DIR/llama.cpp/models/qwen2.5-0.5b-instruct-q8_0.gguf" ]; then
    echo "   -> Downloading Qwen 2.5 0.5B..."
    wget -nc https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/resolve/main/qwen2.5-0.5b-instruct-q8_0.gguf -O "$BASE_DIR/llama.cpp/models/qwen2.5-0.5b-instruct-q8_0.gguf"
else
    echo "    Qwen model is already downloaded. Skipping."
fi

echo "3. Checking whisper.cpp..."
if [ ! -f "$BASE_DIR/whisper.cpp/build/bin/whisper-cli" ]; then
    echo "   -> Building whisper.cpp from scratch..."
    if [ ! -d "$BASE_DIR/whisper.cpp" ]; then
        git clone https://github.com/ggerganov/whisper.cpp
    fi
    cd "$BASE_DIR/whisper.cpp"
    make -j4
    cd "$BASE_DIR"
else
    echo "    whisper.cpp is already built. Skipping."
fi

echo "   -> Checking Whisper Model..."
if [ ! -f "$BASE_DIR/whisper.cpp/models/ggml-tiny.en.bin" ]; then
    echo "   -> Downloading Whisper Tiny.en Model..."
    cd "$BASE_DIR/whisper.cpp"
    bash ./models/download-ggml-model.sh tiny.en
    cd "$BASE_DIR"
else
    echo "    Whisper model is already downloaded. Skipping."
fi

echo ". Checking Piper TTS..."
mkdir -p "$BASE_DIR/piper-tts"
if [ ! -f "$BASE_DIR/piper-tts/piper/piper" ]; then
    echo "   -> Downloading and extracting Piper..."
    cd "$BASE_DIR/piper-tts"
    wget -nc https://github.com/rhasspy/piper/releases/download/v1.2.0/piper_arm64.tar.gz
    tar -xf piper_arm64.tar.gz
    cd "$BASE_DIR"
else
    echo "    Piper binary is already installed. Skipping."
fi

echo "   -> Checking Piper Voice Model..."
if [ ! -f "$BASE_DIR/piper-tts/en_US-lessac-low.onnx" ]; then
    echo "   -> Downloading Piper Voice Model..."
    cd "$BASE_DIR/piper-tts"
    wget -nc https://huggingface.co/rhasspy/piper-voices/resolve/v1.0.0/en/en_US/lessac/low/en_US-lessac-low.onnx
    wget -nc https://huggingface.co/rhasspy/piper-voices/resolve/v1.0.0/en/en_US/lessac/low/en_US-lessac-low.onnx.json
    cd "$BASE_DIR"
else
    echo "    Piper voice is already downloaded. Skipping."
fi

echo "5. Checking Python Environment..."
if [ ! -d "$BASE_DIR/venv" ]; then
    echo "   -> Creating Python Virtual Environment..."
    python3 -m venv "$BASE_DIR/venv"
    source "$BASE_DIR/venv/bin/activate"
    pip install --upgrade pip
    pip install flask requests
else
    echo "   ✅ Python venv is already set up. Skipping."
    # Optional: You could still activate and ensure dependencies are met
    source "$BASE_DIR/venv/bin/activate"
    pip install flask requests --quiet
fi

echo "6. Checking SSL Certificates..."
mkdir -p "$BASE_DIR/certs"
if [ ! -f "$BASE_DIR/certs/cert.pem" ] || [ ! -f "$BASE_DIR/certs/key.pem" ]; then
    echo "   -> Generating self-signed SSL certificates..."
    # Generates a basic certificate valid for 1 year without asking interactive questions
    openssl req -x509 -newkey rsa:2048 -nodes -out "$BASE_DIR/certs/cert.pem" -keyout "$BASE_DIR/certs/key.pem" -days 365 -subj "/C=ID/ST=Jakarta/L=Jakarta/O=Robot/CN=localhost"
else
    echo "    SSL Certificates already exist. Skipping."
fi

echo "========================================"
echo "Verification Complete!"
echo "Your voice robot is ready to go."
echo "Run it using: ./run.sh"
echo "========================================"
