from flask import Flask, render_template, request, Response, jsonify
import subprocess
import requests
import os
import json
import base64
import uuid
import re

app = Flask(__name__)

# Updated file paths for the 'raspi' user
import os

# Dynamically get the folder app.py is currently sitting in
BASE_DIR = os.path.dirname(os.path.abspath(__file__))

WHISPER_CMD = os.path.join(BASE_DIR, "whisper.cpp/build/bin/whisper-cli")
WHISPER_MODEL = os.path.join(BASE_DIR, "whisper.cpp/models/ggml-tiny.en.bin")
LLAMA_API = "http://127.0.0.1:8080/completion"
PIPER_CMD = os.path.join(BASE_DIR, "piper-tts/piper/piper")
PIPER_MODEL = os.path.join(BASE_DIR, "piper-tts/en_US-lessac-low.onnx")
# Global dictionary to track active tasks and interruptions
active_tasks = {}

# Global conversation history
chat_memory = [
    {"role": "system", "content": "You are a helpful, concise robot. Answer directly without formatting."}
]

@app.route('/')
def index():
    return render_template('index.html')

@app.route('/transcribe', methods=['POST'])
def transcribe():
    # 1. Save and convert audio
    audio_file = request.files['audio']
    audio_file.save("input.webm")
    os.system("ffmpeg -y -i input.webm -ar 16000 -ac 1 -c:a pcm_s16le input.wav -loglevel quiet")

    # 2. Transcribe with Whisper
    stt_result = subprocess.run(
        [WHISPER_CMD, "-m", WHISPER_MODEL, "-f", "input.wav", "-nt"], 
        capture_output=True, text=True
    )
    user_text = stt_result.stdout.strip()
    
    # 3. Create a unique task ID for this conversation turn
    task_id = str(uuid.uuid4())
    active_tasks[task_id] = {"interrupt": False}
    
    return jsonify({"text": user_text, "task_id": task_id})

@app.route('/interrupt/<task_id>', methods=['POST'])
def interrupt(task_id):
    # This is the "Barge-in" kill switch
    if task_id in active_tasks:
        active_tasks[task_id]["interrupt"] = True
    return jsonify({"status": "interrupted"})

@app.route('/stream')
def stream():
    user_text = request.args.get('text')
    task_id = request.args.get('task_id')
    
    def generate():
        global chat_memory
        
        # 1. Add user's new message to memory
        chat_memory.append({"role": "user", "content": user_text})
        
        # Safety limit: Keep the system prompt (index 0), but only keep the last 10 messages
        if len(chat_memory) > 11:
            chat_memory = [chat_memory[0]] + chat_memory[-10:]
            print("DEBUG: Trimmed older memory to save RAM.")

        # 2. Build the giant prompt string from the entire memory
        prompt = ""
        for msg in chat_memory:
            prompt += f"<|im_start|>{msg['role']}\n{msg['content']}<|im_end|>\n"
        prompt += "<|im_start|>assistant\n"
        
        # Ask llama-server to STREAM the response
        try:
            response = requests.post(LLAMA_API, json={
                "prompt": prompt,
                "n_predict": 100,
                "stream": True,
                "stop": ["<|im_end|>"]
            }, stream=True)
        except requests.exceptions.RequestException as e:
            print(f"DEBUG: Could not connect to llama-server. Is it running? Error: {e}")
            return

        sentence_buffer = ""
        full_ai_response = "" # Keep track of everything the AI says to save to memory
        
        for line in response.iter_lines():
            # Check for Barge-in interrupt
            if active_tasks.get(task_id, {}).get("interrupt"):
                print(f"Task {task_id} interrupted by user!")
                break
                
            if line:
                data_str = line.decode('utf-8').replace('data: ', '')
                try:
                    data = json.loads(data_str)
                    token = data.get('content', '')
                    sentence_buffer += token
                    full_ai_response += token
                except json.JSONDecodeError:
                    continue
                
                # If we hit punctuation, process the sentence
                if any(char in token for char in ['.', '!', '?']):
                    # Remove <think>...</think> blocks entirely (just in case!)
                    clean_sentence = re.sub(r'<think>.*?</think>', '', sentence_buffer, flags=re.DOTALL)
                    
                    # Strip out any remaining weird characters that might break TTS
                    clean_sentence = clean_sentence.replace('<', '').replace('>', '').replace('\n', ' ').strip()
                    
                    if clean_sentence:
                        print(f"DEBUG: Clean text for Piper: {clean_sentence}")
                        wav_filename = f"/tmp/{uuid.uuid4()}.wav"
                        
                        # Use subprocess to safely pipe the text to Piper
                        subprocess.run(
                            [PIPER_CMD, "--model", PIPER_MODEL, "--output_file", wav_filename],
                            input=clean_sentence,
                            text=True,
                            stderr=subprocess.DEVNULL,
                            stdout=subprocess.DEVNULL
                        )
                        
                        # Read audio and encode to base64 to send over HTTP stream
                        try:
                            with open(wav_filename, "rb") as f:
                                audio_b64 = base64.b64encode(f.read()).decode('utf-8')
                            
                            # Send event to browser
                            payload = json.dumps({'text': clean_sentence, 'audio': audio_b64})
                            yield f"data: {payload}\n\n"
                            
                            os.remove(wav_filename)
                        except FileNotFoundError:
                            print("DEBUG: Piper failed to create the audio file.")
                            
                    sentence_buffer = "" # Clear buffer for the next sentence

        # 3. Once the AI is done talking (or interrupted), save its answer to memory
        if full_ai_response.strip():
            chat_memory.append({"role": "assistant", "content": full_ai_response.strip()})
            print("DEBUG: Saved AI response to memory.")

    return Response(generate(), mimetype='text/event-stream')

if __name__ == '__main__':
    app.run(host='0.0.0.0', port=5000, ssl_context=('certs/cert.pem', 'certs/key.pem'))
