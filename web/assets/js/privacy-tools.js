(() => {
  // 1. Document & ID Photo Redactor (100% Client-Side Canvas Blur / Blackout)
  const redactInput = document.getElementById("redactFileInput");
  const redactCanvas = document.getElementById("redactCanvas");
  const redactModeEl = document.getElementById("redactMode");
  const redactUndoBtn = document.getElementById("btnRedactUndo");
  const redactResetBtn = document.getElementById("btnRedactReset");
  const redactSaveBtn = document.getElementById("btnRedactSave");
  const redactStatus = document.getElementById("redactStatus");

  if (redactCanvas && redactInput) {
    const ctx = redactCanvas.getContext("2d", { willReadFrequently: true });
    let loadedImg = null;
    let boxes = []; // { x, y, w, h, mode }
    let dragStart = null;
    let dragCur = null;

    function drawRedacted() {
      if (!loadedImg) return;
      ctx.clearRect(0, 0, redactCanvas.width, redactCanvas.height);
      ctx.drawImage(loadedImg, 0, 0, redactCanvas.width, redactCanvas.height);

      const allBoxes = dragStart && dragCur
        ? [...boxes, normalizeBox(dragStart, dragCur, redactModeEl?.value || "black")]
        : boxes;

      for (const b of allBoxes) {
        if (b.w < 4 || b.h < 4) continue;
        if (b.mode === "blur") {
          // Strong pixelation + blur so digits/letters cannot be recovered cleanly
          const block = Math.max(8, Math.round(Math.min(b.w, b.h) / 4));
          const sx = Math.max(0, Math.round(b.x));
          const sy = Math.max(0, Math.round(b.y));
          const sw = Math.min(redactCanvas.width - sx, Math.round(b.w));
          const sh = Math.min(redactCanvas.height - sy, Math.round(b.h));
          if (sw > 0 && sh > 0) {
            const tmp = document.createElement("canvas");
            tmp.width = Math.max(1, Math.round(sw / block));
            tmp.height = Math.max(1, Math.round(sh / block));
            const tctx = tmp.getContext("2d");
            tctx.drawImage(redactCanvas, sx, sy, sw, sh, 0, 0, tmp.width, tmp.height);
            ctx.save();
            ctx.imageSmoothingEnabled = false;
            ctx.drawImage(tmp, 0, 0, tmp.width, tmp.height, sx, sy, sw, sh);
            ctx.restore();
          }
        } else {
          ctx.fillStyle = "#020617";
          ctx.fillRect(b.x, b.y, b.w, b.h);
        }
        if (dragStart && dragCur && b === allBoxes[allBoxes.length - 1]) {
          ctx.strokeStyle = "#38bdf8";
          ctx.lineWidth = 2;
          ctx.strokeRect(b.x, b.y, b.w, b.h);
        }
      }
    }

    function normalizeBox(p1, p2, mode) {
      return {
        x: Math.min(p1.x, p2.x),
        y: Math.min(p1.y, p2.y),
        w: Math.abs(p2.x - p1.x),
        h: Math.abs(p2.y - p1.y),
        mode,
      };
    }

    function canvasPoint(evt) {
      const r = redactCanvas.getBoundingClientRect();
      const sx = redactCanvas.width / Math.max(1, r.width);
      const sy = redactCanvas.height / Math.max(1, r.height);
      return {
        x: Math.max(0, Math.min(redactCanvas.width, (evt.clientX - r.left) * sx)),
        y: Math.max(0, Math.min(redactCanvas.height, (evt.clientY - r.top) * sy)),
      };
    }

    function loadRedactBlob(file) {
      if (!file || !file.type.startsWith("image/")) return;
      const reader = new FileReader();
      reader.onload = () => {
        const img = new Image();
        img.onload = () => {
          loadedImg = img;
          boxes = [];
          const maxDim = 2200;
          const scale = Math.max(img.naturalWidth, img.naturalHeight) > maxDim
            ? maxDim / Math.max(img.naturalWidth, img.naturalHeight)
            : 1;
          redactCanvas.width = Math.max(1, Math.round(img.naturalWidth * scale));
          redactCanvas.height = Math.max(1, Math.round(img.naturalHeight * scale));
          redactCanvas.style.display = "block";
          drawRedacted();
          if (redactStatus) {
            redactStatus.textContent = `Loaded (${redactCanvas.width}×${redactCanvas.height}). Drag rectangles over sensitive text, then click Download Redacted PNG (EXIF stripped).`;
          }
        };
        img.src = String(reader.result);
      };
      reader.readAsDataURL(file);
    }

    redactInput.addEventListener("change", (e) => {
      if (e.target.files?.[0]) loadRedactBlob(e.target.files[0]);
      e.target.value = "";
    });

    window.addEventListener("paste", (e) => {
      const items = Array.from(e.clipboardData?.items || []);
      const imgItem = items.find((i) => i.type && i.type.startsWith("image/"));
      if (imgItem) {
        const f = imgItem.getAsFile();
        if (f) loadRedactBlob(f);
      }
    });

    redactCanvas.addEventListener("pointerdown", (e) => {
      if (!loadedImg) return;
      redactCanvas.setPointerCapture(e.pointerId);
      dragStart = canvasPoint(e);
      dragCur = dragStart;
    });
    redactCanvas.addEventListener("pointermove", (e) => {
      if (!dragStart) return;
      dragCur = canvasPoint(e);
      drawRedacted();
    });
    redactCanvas.addEventListener("pointerup", () => {
      if (!dragStart || !dragCur) return;
      const box = normalizeBox(dragStart, dragCur, redactModeEl?.value || "black");
      dragStart = null;
      dragCur = null;
      if (box.w >= 4 && box.h >= 4) boxes.push(box);
      drawRedacted();
    });

    redactUndoBtn?.addEventListener("click", () => {
      boxes.pop();
      drawRedacted();
    });
    redactResetBtn?.addEventListener("click", () => {
      boxes = [];
      drawRedacted();
    });
    redactSaveBtn?.addEventListener("click", () => {
      if (!loadedImg) {
        if (redactStatus) redactStatus.textContent = "Load or paste an image first.";
        return;
      }
      redactCanvas.toBlob((blob) => {
        if (!blob) return;
        const url = URL.createObjectURL(blob);
        const a = document.createElement("a");
        a.href = url;
        a.download = `mlpocr-redacted-${Date.now()}.png`;
        document.body.appendChild(a);
        a.click();
        a.remove();
        URL.revokeObjectURL(url);
        if (redactStatus) redactStatus.textContent = "Saved clean PNG with redactions + EXIF metadata stripped!";
      }, "image/png");
    });
  }

  // 2. Batch Image EXIF & GPS Metadata Stripper
  const exifInput = document.getElementById("exifFileInput");
  const exifOutList = document.getElementById("exifResultList");

  if (exifInput && exifOutList) {
    exifInput.addEventListener("change", async (e) => {
      const files = Array.from(e.target.files || []).filter((f) => f.type.startsWith("image/"));
      exifOutList.innerHTML = "";
      for (const file of files.slice(0, 25)) {
        const card = document.createElement("div");
        card.className = "selection-banner has-items";
        card.style.marginTop = "8px";

        const info = document.createElement("span");
        info.textContent = `Cleaning ${file.name}...`;
        const dlBtn = document.createElement("button");
        dlBtn.type = "button";
        dlBtn.className = "btn btn-sm btn-primary";
        dlBtn.textContent = "Download Clean Image";
        dlBtn.disabled = true;

        card.appendChild(info);
        card.appendChild(dlBtn);
        exifOutList.appendChild(card);

        try {
          const buf = await file.arrayBuffer();
          const hasExifHeader = new Uint8Array(buf).slice(0, 4096).some((b, idx, arr) =>
            b === 0x45 && arr[idx + 1] === 0x78 && arr[idx + 2] === 0x69 && arr[idx + 3] === 0x66
          );
          const url = URL.createObjectURL(file);
          const img = await new Promise((res, rej) => {
            const i = new Image();
            i.onload = () => res(i);
            i.onerror = rej;
            i.src = url;
          });
          URL.revokeObjectURL(url);

          const canvas = document.createElement("canvas");
          canvas.width = img.naturalWidth;
          canvas.height = img.naturalHeight;
          const cctx = canvas.getContext("2d");
          cctx.drawImage(img, 0, 0);

          const mime = file.type === "image/png" ? "image/png" : "image/jpeg";
          const cleanBlob = await new Promise((res) => canvas.toBlob(res, mime, 0.94));
          const kbBefore = Math.round(file.size / 1024);
          const kbAfter = Math.round((cleanBlob?.size || 0) / 1024);
          info.textContent = `${file.name} (${img.naturalWidth}×${img.naturalHeight}) • ${
            hasExifHeader ? "EXIF/Camera tags stripped" : "Re-encoded cleanly"
          } (${kbBefore} KB → ${kbAfter} KB)`;

          dlBtn.disabled = false;
          dlBtn.addEventListener("click", () => {
            const dlUrl = URL.createObjectURL(cleanBlob);
            const a = document.createElement("a");
            a.href = dlUrl;
            a.download = "clean-" + file.name.replace(/\.\w+$/, mime === "image/png" ? ".png" : ".jpg");
            document.body.appendChild(a);
            a.click();
            a.remove();
            URL.revokeObjectURL(dlUrl);
          });
        } catch {
          info.textContent = `Could not process ${file.name}.`;
        }
      }
      e.target.value = "";
    });
  }

  // 3. PDF Metadata Cleaner (via pdf-lib in browser RAM)
  const pdfCleanInput = document.getElementById("pdfCleanInput");
  const pdfCleanMeta = document.getElementById("pdfCleanMeta");
  const pdfCleanBtn = document.getElementById("btnSaveCleanPdf");
  let loadedPdfFile = null;
  let loadedPdfBytes = null;

  if (pdfCleanInput && pdfCleanBtn) {
    pdfCleanInput.addEventListener("change", async (e) => {
      const f = e.target.files?.[0];
      if (!f) return;
      if (!window.PDFLib) {
        if (pdfCleanMeta) pdfCleanMeta.textContent = "PDF library is still loading. Try again in 2 seconds.";
        return;
      }
      try {
        loadedPdfBytes = await f.arrayBuffer();
        loadedPdfFile = f;
        const doc = await window.PDFLib.PDFDocument.load(loadedPdfBytes, { ignoreEncryption: true });
        const summary = [
          `Title: ${doc.getTitle() || "(none)"}`,
          `Author: ${doc.getAuthor() || "(none)"}`,
          `Creator: ${doc.getCreator() || "(none)"}`,
          `Producer: ${doc.getProducer() || "(none)"}`,
          `Pages: ${doc.getPageCount()}`,
        ].join(" · ");
        if (pdfCleanMeta) pdfCleanMeta.textContent = summary;
        pdfCleanBtn.disabled = false;
      } catch {
        if (pdfCleanMeta) pdfCleanMeta.textContent = "Could not open this PDF cleanly.";
        pdfCleanBtn.disabled = true;
      }
      e.target.value = "";
    });

    pdfCleanBtn.addEventListener("click", async () => {
      if (!loadedPdfBytes || !window.PDFLib) return;
      pdfCleanBtn.disabled = true;
      try {
        const doc = await window.PDFLib.PDFDocument.load(loadedPdfBytes, { ignoreEncryption: true });
        doc.setTitle("");
        doc.setAuthor("");
        doc.setSubject("");
        doc.setKeywords([]);
        doc.setCreator("");
        doc.setProducer("");
        const outBytes = await doc.save();
        const blob = new Blob([outBytes], { type: "application/pdf" });
        const url = URL.createObjectURL(blob);
        const a = document.createElement("a");
        a.href = url;
        a.download = "clean-" + (loadedPdfFile?.name || "document.pdf");
        document.body.appendChild(a);
        a.click();
        a.remove();
        URL.revokeObjectURL(url);
        if (pdfCleanMeta) pdfCleanMeta.textContent = "✓ Stripped Title, Author, Subject, Keywords, Creator & Producer cleanly!";
      } catch {
        if (pdfCleanMeta) pdfCleanMeta.textContent = "Could not strip metadata from this PDF.";
      } finally {
        pdfCleanBtn.disabled = false;
      }
    });
  }
})();
