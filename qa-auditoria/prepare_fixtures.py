"""Solo genera archivos ficticios para el navegador QA."""
from pathlib import Path
import wave
from PIL import Image
root=Path(__file__).resolve().parents[2]/'evidencia-auditoria'
root.mkdir(exist_ok=True)
Image.new('RGB',(80,80),'#4080c0').save(root/'foto-ficticia.png')
with wave.open(str(root/'audio-ficticio.wav'),'wb') as audio:
    audio.setnchannels(1)
    audio.setsampwidth(2)
    audio.setframerate(16000)
    audio.writeframes(b'\0\0'*16000)
