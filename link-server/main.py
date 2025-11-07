# main.py
import os, re, json, tempfile, subprocess, shutil
from datetime import datetime
from typing import Optional

import requests
from bs4 import BeautifulSoup
from fastapi import FastAPI, Form
from fastapi.responses import JSONResponse
import openai

# ==== 環境變數 ====
OPENAI_API_KEY = os.getenv("OPENAI_API_KEY", "")
openai.api_key = OPENAI_API_KEY

ENABLE_STT = os.getenv("ENABLE_STT", "1") == "1"      # 是否開啟語音轉文字
ENABLE_OCR = os.getenv("ENABLE_OCR", "1") == "1"      # 是否開啟畫面 OCR
FPS = int(os.getenv("OCR_FPS", "2"))                  # 抽幀頻率

app = FastAPI()

# ---- Util: 抓公開說明文字（og:description） ----
def extract_description(url: str) -> str:
    try:
        res = requests.get(url, headers={"User-Agent": "Mozilla/5.0"}, timeout=10)
        soup = BeautifulSoup(res.text, "html.parser")
        meta = soup.find("meta", {"property": "og:description"}) or soup.find("meta", {"name":"description"})
        return (meta.get("content") or "").strip() if meta else ""
    except Exception:
        return ""

# ---- Util: 下載 YouTube 音訊（其他站點請審慎遵守 TOS）----
def download_audio(url: str, out_dir: str) -> Optional[str]:
    try:
        out_path = os.path.join(out_dir, "audio.m4a")
        cmd = ["yt-dlp", "-x", "--audio-format", "m4a", "-o", out_path, url]
        subprocess.run(cmd, check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        if os.path.exists(out_path):
            return out_path
        print("⚠️ [audio] yt-dlp finished but file missing:", out_path)
        return None
    except subprocess.CalledProcessError as exc:
        print("❌ [audio] yt-dlp failed:", exc.stderr.decode(errors="ignore"))
        return None
    except Exception as exc:
        print("❌ [audio] unexpected error:", exc)
        return None

# ---- Util: Whisper 轉文字 ----
def transcribe_with_whisper(audio_path: str) -> str:
    try:
        with open(audio_path, "rb") as f:
            resp = openai.audio.transcriptions.create(model="whisper-1", file=f)
        text = (resp.text or "").strip()
        if not text:
            print("⚠️ [whisper] no text returned")
        else:
            print("🗣️ [whisper]", text[:200])
        return text
    except Exception as exc:
        print("❌ [whisper] failed:", exc)
        return ""

# ---- Util: 下載影片檔（必要時）----
def download_video(url: str, out_dir: str) -> Optional[str]:
    try:
        out_path = os.path.join(out_dir, "video.mp4")
        cmd = ["yt-dlp", "-f", "mp4", "-o", out_path, url]
        subprocess.run(cmd, check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        if os.path.exists(out_path):
            return out_path
        print("⚠️ [video] yt-dlp finished but file missing:", out_path)
        return None
    except subprocess.CalledProcessError as exc:
        print("❌ [video] yt-dlp failed:", exc.stderr.decode(errors="ignore"))
        return None
    except Exception as exc:
        print("❌ [video] unexpected error:", exc)
        return None

# ---- Util: 抽幀 + OCR ----
def ocr_from_video(video_path: str, fps: int = 2) -> str:
    frames_dir = os.path.join(os.path.dirname(video_path), "frames")
    os.makedirs(frames_dir, exist_ok=True)
    try:
        vf = f"fps={fps},crop=iw:ih*0.25:0:ih*0.75"
        subprocess.run(
            ["ffmpeg", "-i", video_path, "-vf", vf, "-q:v", "2", f"{frames_dir}/frame_%05d.jpg",
             "-hide_banner", "-loglevel", "error"],
            check=True
        )
    except Exception as exc:
        print("⚠️ [ocr] crop extract failed, fallback:", exc)
        subprocess.run(
            ["ffmpeg", "-i", video_path, "-vf", f"fps={fps}", "-q:v", "2", f"{frames_dir}/frame_%05d.jpg",
             "-hide_banner", "-loglevel", "error"],
            check=False
        )

    text_chunks = []
    try:
        from paddleocr import PaddleOCR
        ocr = PaddleOCR(use_angle_cls=True, lang='ch')
        import glob, os as _os
        for img in sorted(glob.glob(_os.path.join(frames_dir, "frame_*.jpg"))):
            res = ocr.ocr(img, cls=True)
            for line in res:
                txt = line[1][0]
                conf = float(line[1][1])
                if conf >= 0.6:
                    text_chunks.append(txt)
    except Exception as exc:
        print("⚠️ [ocr] paddleocr failed, try easyocr:", exc)
        try:
            import easyocr, glob, os as _os
            reader = easyocr.Reader(['ch_sim','en'])
            for img in sorted(glob.glob(_os.path.join(frames_dir, "frame_*.jpg"))):
                result = reader.readtext(img, detail=0, paragraph=True)
                text_chunks.extend(result)
        except Exception as inner_exc:
            print("❌ [ocr] easyocr failed:", inner_exc)

    text = "\n".join(text_chunks).strip()
    if text:
        print("📺 [ocr]", text[:200])
    else:
        print("⚠️ [ocr] no text extracted")
    return text

# ---- Util: 用 GPT 做分類 + 抽日期（輸出 ClipSummary 形狀） ----
def analyze_text_with_gpt(full_text: str, url: str, note: Optional[str]) -> dict:
    # 請保持和 iOS 端 OpenAIService 的規格一致
    system = """
你是短影音整理助理。務必輸出以下 JSON：
{
 "title": string,
 "summary": string,
 "category": string,
 "action": { "description": string, "date": string } 或 null
}
規則：
- title：6~12 個繁中，明確描述主題；summary：20~40 字；category 從 ["電影","影集","娛樂","美食","旅遊","音樂","體育","科技","生活","學習","時事","其他"] 範圍內選。
- 若文字含日期/活動，action = { description(<=20字), date(ISO 8601: YYYY-MM-DD 或 YYYY-MM-DDTHH:MM) }；否則 action=null。
- 只回上述 JSON，勿加解釋。
"""
    user = f"影片連結：{url}\n" \
           f"{'使用者備註：' + note + '\\n' if note else ''}" \
           f"可取得的文字如下（說明欄 + 語音轉文字 + 畫面OCR）：\n{full_text}\n"

    try:
        resp = openai.chat.completions.create(
            model="gpt-4o-mini",
            messages=[{"role":"system","content":system},{"role":"user","content":user}],
            temperature=0.3,
            response_format={"type":"json_object"}
        )
        obj = json.loads(resp.choices[0].message.content)
        # 防呆：補欄位
        obj.setdefault("title", "")
        obj.setdefault("summary", "")
        obj.setdefault("category", "其他")
        if obj.get("action") and not isinstance(obj["action"], dict):
            obj["action"] = None
        return obj
    except Exception:
        # 最小 fallback
        return {
            "title": (requests.utils.urlparse(url).hostname or "未命名"),
            "summary": "",
            "category": "其他",
            "action": None
        }

@app.post("/ingest")
def ingest(url: str = Form(...), note: Optional[str] = Form(None)):
    desc_text = extract_description(url)

    # 建立工作目錄
    work = tempfile.mkdtemp(prefix="ingest_")
    audio_text = ""
    ocr_text = ""

    try:
        # 語音（YouTube 成功率高；IG/TikTok 視 TOS 與是否可抓取而定）
        audio_path = None
        if ENABLE_STT:
            audio_path = download_audio(url, work)
            if audio_path:
                audio_text = transcribe_with_whisper(audio_path)
            else:
                print("⚠️ [stt] audio download skipped")

        # 影格 OCR（若能抓到影片檔）
        if ENABLE_OCR:
            video_path = download_video(url, work)
            if video_path:
                ocr_text = ocr_from_video(video_path, fps=FPS)
            else:
                print("⚠️ [ocr] video download skipped")

        full_text = "\n".join(t for t in [desc_text, audio_text, ocr_text] if t).strip()
        print("📝 [full_text]", (full_text[:300] + "...") if len(full_text) > 300 else full_text)
        result = analyze_text_with_gpt(full_text or desc_text or "", url, note)
        print("👉 ingest response:", json.dumps(result, ensure_ascii=False))

        # 回傳形狀 = iOS 的 ClipSummary
        return JSONResponse(content=result)
    finally:
        shutil.rmtree(work, ignore_errors=True)
