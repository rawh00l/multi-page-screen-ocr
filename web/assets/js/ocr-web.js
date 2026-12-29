(function () {
  const OCR_PROMPT_UNICODE =
    "Transcribe EVERY line, heading, numbered item, branch, and handwritten label in this image completely from top to bottom. Include cursive and handwritten notes verbatim, preserving original script and language (English, Hindi, Tamil, or other Unicode characters) without translating. Preserve line breaks and list numbers. NEVER use LaTeX syntax, $ dollar signs, \\begin{bmatrix}, \\frac, or backslash commands — output ONLY pure plain Unicode text (e.g., write x², -36, |A|, ±, √, ∫, ∑, ≤, ≥, ≠, ÷, ×). For matrices and determinants, draw aligned multi-line Unicode box brackets (⎡ ... ⎤ / ⎢ ... ⎥ / ⎣ ... ⎦, or | ... | for determinants) with each row on its own line. Do not stop early, summarize, or omit lines. Output ONLY the transcribed text with no commentary or markdown code fences.";

  const OCR_PROMPT_LATEX =
    "Transcribe EVERY line, heading, numbered item, branch, and handwritten label in this image completely from top to bottom. Include cursive and handwritten notes verbatim, preserving original script/language, line breaks, and MCQ options cleanly. Format ALL mathematical expressions, powers, fractions, roots, integrals, and matrices using clean standard LaTeX ($...$ inline and $$...$$ for display equations/matrices with \\begin{bmatrix}...\\end{bmatrix}, \\frac{...}{...}, \\pm, etc.) so it can be pasted directly into Microsoft Word, Notion, or Overleaf. Do not stop early, summarize, or omit lines. Output ONLY the transcribed text with no commentary or markdown code fences.";

  const OCR_PROMPT_TABLE =
    "Transcribe EVERY line, heading, and table in this image completely from top to bottom. Represent EVERY table, marksheet, schedule, invoice, or multi-column grid as clean GitHub-Flavored Markdown tables using | Column 1 | Column 2 | rows with a | --- | --- | separator line and one row per line. Preserve empty cells as | | cleanly and keep original Unicode text (English, Hindi, Tamil, currency/math symbols). Output ONLY the transcribed text and Markdown tables with no commentary or markdown code fences.";

  const OCR_PROMPT_MARKDOWN =
    "Transcribe EVERY line, heading, list, table, code snippet, and equation in this image completely from top to bottom as clean Notion/Obsidian-ready Markdown. Use # / ## headings for titles and section headers, - or 1. for bullet/numbered lists, fenced ``` code blocks for code, | Column 1 | Column 2 | GitHub-Flavored Markdown tables for any tables, and standard $...$ inline / $$...$$ display LaTeX for mathematical equations and matrices. Preserve original script/language (English, Hindi, Tamil, etc.) verbatim. Output ONLY the Markdown note itself with no conversational preamble and no outer ```markdown wrapper.";

  function formatMarkdownNote(text) {
    let s = String(text || "").trim();
    if (!s) return "";
    const outerFence = /^```(?:markdown|md)?\s*\r?\n([\s\S]*?)\r?\n```$/i.exec(s);
    if (outerFence) s = outerFence[1].trim();
    return s
      .split(/\r?\n/)
      .map((line) => {
        const t = line.trim();
        if (/^[•◦▪●]\s+/.test(t)) return "- " + t.replace(/^[•◦▪●]\s+/, "");
        return line.replace(/[ \t]+$/g, "");
      })
      .join("\n")
      .replace(/\n{3,}/g, "\n\n")
      .trim();
  }

  function parseTableRows(text) {
    const lines = String(text || "").split(/\r?\n/);
    const mdRows = [];
    for (const raw of lines) {
      const t = raw.trim();
      if (!t || !t.includes("|")) continue;
      if (/^\|?\s*:?-{2,}:?\s*(\|\s*:?-{2,}:?\s*)+\|?$/.test(t)) continue;
      let inner = t;
      if (inner.startsWith("|")) inner = inner.slice(1);
      if (inner.endsWith("|")) inner = inner.slice(0, -1);
      const cells = inner.split("|").map((c) => c.trim());
      if (cells.length >= 2 || cells.some((c) => c.length > 0)) mdRows.push(cells);
    }
    if (mdRows.length >= 2) return mdRows;

    const nonEmpty = lines.map((l) => l.trimEnd()).filter((l) => l.trim().length > 0);
    const hasTabs = nonEmpty.some((l) => l.includes("\t"));
    if (hasTabs) {
      return nonEmpty.map((l) => l.split("\t").map((c) => c.trim()));
    }
    const multiSpaceCount = nonEmpty.filter((l) => /\S\s{2,}\S/.test(l)).length;
    if (multiSpaceCount >= 2) {
      return nonEmpty.map((l) => l.trim().split(/\s{2,}/).map((c) => c.trim()));
    }
    return nonEmpty.map((l) => [l.trim()]);
  }

  function convertTextToDelimited(text, kind = "csv") {
    const rows = parseTableRows(text);
    if (!rows.length) return "";
    if (kind === "tsv") {
      return rows
        .map((row) => row.map((cell) => String(cell ?? "").replace(/[\t\r\n]+/g, " ")).join("\t"))
        .join("\r\n");
    }
    return rows
      .map((row) =>
        row
          .map((cell) => {
            const val = String(cell ?? "");
            return /[",\r\n]/.test(val) ? `"${val.replace(/"/g, '""')}"` : val;
          })
          .join(",")
      )
      .join("\r\n");
  }

  function convertLatexMathToUnicode(text) {
    let s = String(text || "");
    if (!s.trim()) return "";
    const formatInline = (expr) =>
      String(expr || "")
        .replace(/\\frac\{([A-Za-z0-9]+)\}\{([A-Za-z0-9]+)\}/g, "$1/$2")
        .replace(/\\frac\{([^{}]+)\}\{([^{}]+)\}/g, "($1)/($2)")
        .replace(/\\sqrt\{([^{}]+)\}/g, "√($1)")
        .replace(/\\pm\b/g, "±")
        .replace(/\\mp\b/g, "∓")
        .replace(/\\times\b/g, "×")
        .replace(/\\div\b/g, "÷")
        .replace(/\\cdot\b/g, "·")
        .replace(/\\leq?\b/g, "≤")
        .replace(/\\geq?\b/g, "≥")
        .replace(/\\neq?\b/g, "≠")
        .replace(/\\approx\b/g, "≈")
        .replace(/\\rightarrow\b|\\to\b/g, "→")
        .replace(/\\Rightarrow\b/g, "⇒")
        .replace(/\\infty\b/g, "∞")
        .replace(/\\int\b/g, "∫")
        .replace(/\\sum\b/g, "∑")
        .replace(/\\prod\b/g, "∏")
        .replace(/\\pi\b/g, "π")
        .replace(/\\theta\b/g, "θ")
        .replace(/\\alpha\b/g, "α")
        .replace(/\\beta\b/g, "β")
        .replace(/\\Delta\b/g, "Δ")
        .replace(/\^\{-1\}/g, "⁻¹")
        .replace(/\^\{?0\}?/g, "⁰")
        .replace(/\^\{?1\}?/g, "¹")
        .replace(/\^\{?2\}?/g, "²")
        .replace(/\^\{?3\}?/g, "³")
        .replace(/_\{?0\}?/g, "₀")
        .replace(/_\{?1\}?/g, "₁")
        .replace(/_\{?2\}?/g, "₂")
        .replace(/_\{?3\}?/g, "₃");

    s = s
      .replace(/\$\$([^$]{1,1200}?)\$\$/g, "$1")
      .replace(/\$([^$\r\n]{1,300}?)\$/g, "$1")
      .replace(/\$([^$]{1,600}?\\end\{[^}]+\}[^$\r\n]*)\$/g, "$1");

    const matRe = /\\begin\{(bmatrix|pmatrix|vmatrix|Bmatrix|matrix)\}([\s\S]*?)\\end\{\1\}/;
    let guard = 0;
    while (matRe.test(s) && guard++ < 12) {
      const m = matRe.exec(s);
      const kind = m[1];
      const rawRows = m[2].split(/\\\\/).map((r) => r.trim()).filter(Boolean);
      const parsedRows = rawRows.map((rr) => rr.split("&").map((c) => formatInline(c.trim()).trim()));
      const colCount = parsedRows.reduce((mx, r) => Math.max(mx, r.length), 0);
      const widths = Array(colCount).fill(0);
      for (const cells of parsedRows) {
        for (let c = 0; c < cells.length; c++) widths[c] = Math.max(widths[c], cells[c].length);
      }
      const lineStart = s.lastIndexOf("\n", Math.max(0, m.index - 1));
      const colOffset = lineStart >= 0 ? m.index - lineStart - 1 : m.index;
      const indent = " ".repeat(Math.max(0, Math.min(24, colOffset)));
      const rowTotal = parsedRows.length;
      const rendered = parsedRows.map((cells, r) => {
        const inner = Array.from({ length: colCount }, (_, c) => (cells[c] || "").padStart(widths[c])).join("  ");
        let lb = "[", rb = "]";
        if (kind === "vmatrix") { lb = "|"; rb = "|"; }
        else if (kind === "pmatrix") {
          if (rowTotal === 1) { lb = "("; rb = ")"; }
          else if (r === 0) { lb = "⎛"; rb = "⎞"; }
          else if (r === rowTotal - 1) { lb = "⎝"; rb = "⎠"; }
          else { lb = "⎜"; rb = "⎟"; }
        } else if (rowTotal > 1) {
          if (r === 0) { lb = "⎡"; rb = "⎤"; }
          else if (r === rowTotal - 1) { lb = "⎣"; rb = "⎦"; }
          else { lb = "⎢"; rb = "⎥"; }
        }
        return `${r === 0 ? "" : indent}${lb} ${inner} ${rb}`;
      });
      s = s.slice(0, m.index) + rendered.join("\n") + s.slice(m.index + m[0].length);
    }

    s = formatInline(s);
    return s.trim();
  }

  function getSelectedMathFormat() {
    if (state.outputFormat) return state.outputFormat;
    if (elChkTableMode && elChkTableMode.checked) return "table";
    return elChkMathLatex && elChkMathLatex.checked ? "latex" : "unicode";
  }

  const TESSERACT_LANG_LABELS = {
    Auto: "Auto",
    eng: "English",
    hin: "Hindi",
    tam: "Tamil",
    ben: "Bengali",
    tel: "Telugu",
    mar: "Marathi",
    ara: "Arabic",
    chi_sim: "Chinese",
    jpn: "Japanese",
    spa: "Spanish",
    fra: "French",
    deu: "German",
  };

  function getSelectedOcrLangCode() {
    const raw = (elSelOcrLang?.value || "Auto").trim();
    return raw || "Auto";
  }

  function getSelectedTranslateTo() {
    const raw = (elSelTranslateTo?.value || "Off").trim();
    return raw || "Off";
  }

  function getOcrPrompt(mathFormat, sourceLang = getSelectedOcrLangCode(), translateTo = getSelectedTranslateTo()) {
    let base = OCR_PROMPT_UNICODE;
    if (mathFormat === "latex") base = OCR_PROMPT_LATEX;
    else if (mathFormat === "table") base = OCR_PROMPT_TABLE;
    else if (mathFormat === "markdown") base = OCR_PROMPT_MARKDOWN;

    const langLabel = TESSERACT_LANG_LABELS[sourceLang] || sourceLang;
    const srcHint =
      sourceLang && sourceLang !== "Auto"
        ? ` The primary script/language in the image is ${langLabel} — recognize its characters accurately.`
        : "";
    const transHint =
      translateTo && translateTo !== "Off"
        ? ` After reading, TRANSLATE the entire extracted text naturally and accurately into ${translateTo}, preserving headings, lists, tables, and mathematical symbols cleanly. Output ONLY the ${translateTo} translation.`
        : "";
    return base + srcHint + transHint;
  }

  function normalizeMathGlitches(text) {
    return String(text || "").replace(/(^|[\s=(,])\+\-(\s*(?:\d|[a-zA-Z(]))/g, "$1±$2");
  }

  function cleanExtractedText(text) {
    if (!text || !String(text).trim()) return "";
    const lines = normalizeMathGlitches(text).split(/\r?\n/);
    const out = [];
    let blankRun = 0;
    for (const raw of lines) {
      const keepSpacing = /[⎡⎢⎣⎤⎥⎦]|\\begin\{/.test(raw);
      const t = keepSpacing ? raw.replace(/[ \t]+$/g, "") : raw.replace(/[ \t]{2,}/g, " ").trim();
      if (!t.trim()) {
        blankRun++;
        if (blankRun <= 1 && out.length > 0) out.push("");
      } else {
        blankRun = 0;
        out.push(t);
      }
    }
    return out.join("\n").trim();
  }

  function looksLikeMathOrMatrix(text) {
    const src = String(text || "");
    if (!src.trim()) return false;
    if (/[∫∑∏√±≤≥≠∞∂∇]/.test(src)) return true;
    if (/(^|[\s=])\+\-\s*[0-9a-zA-Z(]/.test(src)) return true;
    const lines = src.split(/\r?\n/).map((l) => l.trim()).filter(Boolean);
    const hasSplitBracket = lines.some((l) => {
      const opens = (l.match(/\[/g) || []).length;
      const closes = (l.match(/\]/g) || []).length;
      return opens !== closes;
    });
    const shortMathRows = lines.filter((l) => /^[0-9a-zA-Z+\-*/=^()\[\]|\s]{1,18}$/.test(l) && /\d/.test(l)).length;
    const mathKeyword = /\b(matrix|determinant|integral|derivative|equation|evaluate|value of x)\b/i.test(src);
    return (hasSplitBracket && (mathKeyword || shortMathRows >= 1)) || (mathKeyword && shortMathRows >= 2);
  }

  // Strictly confined to this single browser tab's JavaScript memory.
  // Never written to localStorage, sessionStorage, IndexedDB, cookies, or our server.
  let tabScopedGeminiKey = "";
  let tabCachedModels = [];
  let tesseractWorker = null;
  let tesseractWorkerLang = "";
  let isEditingSavedKey = false;

  const state = {
    engine: "standard", // "standard" | "vision"
    outputFormat: "unicode", // "unicode" | "table" | "latex"
    queue: [], // { id, name, dataUrl, width, height }
    lastSnapshots: [], // [{ name, dataUrl }] preserved after queue runs for Side-by-Side Compare
    compareIdx: 0,
    isProcessing: false,
    extractedCurrentQueue: false,
    hadStandardQueue: false,
    visionUploadConfirmed: false,
    dailyLimit: 5,
    remainingFree: null,
    freeAiConfigured: false,
  };

  // DOM References
  const elEngineStd = document.getElementById("btnEngineStandard");
  const elEngineVision = document.getElementById("btnEngineVision");
  const elEngineHint = document.getElementById("engineHintText");
  const elToggleByok = document.getElementById("btnToggleByokDrawer");
  const elQuotaBadge = document.getElementById("quotaBadge");
  const elByokBar = document.getElementById("byokBar");
  const elByokInput = document.getElementById("inputTabKey");
  const elBtnSaveKey = document.getElementById("btnSaveTabKey");
  const elBtnClearKey = document.getElementById("btnClearTabKey");
  const elByokStatus = document.getElementById("byokStatus");

  const elDropzone = document.getElementById("dropzone");
  const elFileImages = document.getElementById("fileImages");
  const elFilePdf = document.getElementById("filePdf");
  const elBtnAddImages = document.getElementById("btnAddImages");
  const elBtnAddPdf = document.getElementById("btnAddPdf");
  const elBtnPaste = document.getElementById("btnPasteImage");
  const elBtnLoadSample = document.getElementById("btnLoadSample");
  const elBtnClearQueue = document.getElementById("btnClearQueue");

  const elSelectionBanner = document.getElementById("selectionBanner");
  const elSelectionText = document.getElementById("selectionBannerText");
  const elQueueBadge = document.getElementById("queueCountBadge");
  const elThumbStrip = document.getElementById("thumbStrip");

  const elChkBoostInk = document.getElementById("chkBoostInk");
  const elChkUpscale = document.getElementById("chkUpscale");
  const elChkPageLabels = document.getElementById("chkPageLabels");
  const elChkScanQr = document.getElementById("chkScanQr");
  const elChkMathLatex = document.getElementById("chkMathLatex");
  const elChkTableMode = document.getElementById("chkTableMode");
  const elFormatBtns = Array.from(document.querySelectorAll("[data-format]"));
  const elSelOcrLang = document.getElementById("selOcrLang");
  const elSelTranslateTo = document.getElementById("selTranslateTo");
  const elBtnTranslateOut = document.getElementById("btnTranslateOutput");
  const elBtnToggleOptions = document.getElementById("btnToggleOptions");
  const elAdvOptionsRow = document.getElementById("advancedOptionsRow");

  const elBtnRunOcr = document.getElementById("btnRunOcr");
  const elProgressWrap = document.getElementById("progressWrap");
  const elProgressFill = document.getElementById("progressFill");
  const elProgressLabel = document.getElementById("progressLabel");

  const elAlertBox = document.getElementById("ocrAlert");
  const elAlertMsg = document.getElementById("ocrAlertMsg");
  const elAlertActions = document.getElementById("ocrAlertActions");

  const elOutput = document.getElementById("outputText");
  const elOutputMeta = document.getElementById("outputMeta");
  const elOutputEmptyHint = document.getElementById("outputEmptyHint");
  const elOutputActionsGroup = document.getElementById("outputActionsGroup");
  const elBtnCleanText = document.getElementById("btnCleanText");
  const elBtnClearOutput = document.getElementById("btnClearOutput");
  const elBtnCopyOutput = document.getElementById("btnCopyOutput");
  const elBtnCopyExcel = document.getElementById("btnCopyExcel");
  const elBtnDownloadCsv = document.getElementById("btnDownloadCsv");
  const elBtnDownloadMd = document.getElementById("btnDownloadMd");
  const elBtnDownloadPdf = document.getElementById("btnDownloadPdf");
  const elBtnDownloadTxt = document.getElementById("btnDownloadTxt");
  const elBtnToggleCompare = document.getElementById("btnToggleCompare");
  const elCompareWrap = document.getElementById("comparePhotoWrap");
  const elCompareImg = document.getElementById("comparePreviewImg");
  const elCompareLabel = document.getElementById("comparePhotoLabel");
  const elBtnComparePrev = document.getElementById("btnComparePrev");
  const elBtnCompareNext = document.getElementById("btnCompareNext");
  const elNextStepCue = document.getElementById("nextStepCue");
  const elBtnWhatsNewWeb = document.getElementById("btnWhatsNewWeb");
  const elWhatsNewDrawer = document.getElementById("whatsNewDrawer");

  if (!elDropzone) return;

  if (window.pdfjsLib && window.pdfjsLib.GlobalWorkerOptions) {
    window.pdfjsLib.GlobalWorkerOptions.workerSrc =
      "https://cdnjs.cloudflare.com/ajax/libs/pdf.js/3.11.174/pdf.worker.min.js";
  } else {
    window.addEventListener("DOMContentLoaded", () => {
      if (window.pdfjsLib && window.pdfjsLib.GlobalWorkerOptions) {
        window.pdfjsLib.GlobalWorkerOptions.workerSrc =
          "https://cdnjs.cloudflare.com/ajax/libs/pdf.js/3.11.174/pdf.worker.min.js";
      }
    });
  }

  window.addEventListener("pagehide", () => {
    tabScopedGeminiKey = "";
    tabCachedModels = [];
  });

  function updateGuidedFlow() {
    const targets = [
      elBtnAddImages,
      elBtnAddPdf,
      elBtnRunOcr,
      elBtnCopyOutput,
      elBtnCopyExcel,
      elBtnDownloadCsv,
      elBtnDownloadMd,
      elBtnDownloadPdf,
      elBtnDownloadTxt,
      elToggleByok,
    ];
    targets.forEach((el) => el && el.classList.remove("next-step-focus"));

    const count = state.queue.length;
    const out = (elOutput?.value || "").trim();
    const fmt = getSelectedMathFormat();
    const isTable = fmt === "table" || (/\|[^\n]+\|/.test(out) && /\n\s*\|?\s*-{2,}/.test(out));
    const isMarkdown = fmt === "markdown" && !isTable;
    const needsCloudConfirm =
      state.engine === "vision" && count > 0 && state.hadStandardQueue && !state.visionUploadConfirmed;

    if (elBtnRunOcr) {
      elBtnRunOcr.disabled = Boolean(state.isProcessing || needsCloudConfirm);
      elBtnRunOcr.title = needsCloudConfirm
        ? "Confirm AI Vision upload in the alert above or switch back to Local Standard first"
        : "";
    }

    // Contextual Output Toolbar & Primary Button Swap (One Primary Action per View)
    if (elOutputActionsGroup) elOutputActionsGroup.style.display = out.length > 0 ? "flex" : "none";
    if (elOutputEmptyHint) elOutputEmptyHint.style.display = out.length > 0 ? "none" : "inline";
    if (elBtnCopyOutput) elBtnCopyOutput.classList.toggle("btn-primary", !isTable);
    if (elBtnCopyExcel) elBtnCopyExcel.classList.toggle("btn-primary", isTable);
    if (elBtnDownloadMd) elBtnDownloadMd.classList.toggle("btn-primary", isMarkdown);

    // Calm Single-Target Highlighting (strictly 1 next primary button at a time)
    if (state.extractedCurrentQueue && out.length > 0 && !state.isProcessing) {
      if (isTable) {
        if (elBtnCopyExcel) elBtnCopyExcel.classList.add("next-step-focus");
        if (elNextStepCue) elNextStepCue.textContent = "Done! Table ready → Click Copy for Excel or Save .csv";
      } else if (isMarkdown) {
        if (elBtnDownloadMd) elBtnDownloadMd.classList.add("next-step-focus");
        if (elNextStepCue) elNextStepCue.textContent = "Done! Markdown ready → Copy All or Save .md for Notion/Obsidian";
      } else {
        if (elBtnCopyOutput) elBtnCopyOutput.classList.add("next-step-focus");
        if (elNextStepCue) elNextStepCue.textContent = "Done! Copied to clipboard → Paste anywhere or Save .txt";
      }
      return;
    }

    const acctUser = window.MlpAuth?.getState?.()?.user;
    if (count > 0 && state.engine === "vision" && !tabScopedGeminiKey && !acctUser?.hasSavedKey && state.freeAiConfigured && state.remainingFree === 0) {
      if (elToggleByok) elToggleByok.classList.add("next-step-focus");
      if (elNextStepCue) elNextStepCue.textContent = "Step 2/3 → Daily quota used: paste your own Gemini key or switch to Offline Print";
      return;
    }

    if (needsCloudConfirm) {
      if (elNextStepCue) {
        elNextStepCue.textContent = "Step 2/3 → Confirm AI Vision upload above (or Keep Local Standard)";
      }
      return;
    }

    if (count > 0 && !state.isProcessing) {
      if (elBtnRunOcr) elBtnRunOcr.classList.add("next-step-focus");
      if (elNextStepCue) {
        elNextStepCue.textContent = `Step 2/3 → Ready (${count} queued)! Click Extract & Copy Text (Ctrl+Enter)`;
      }
      return;
    }

    if (out.length > 0 && !state.isProcessing) {
      if (isTable) {
        if (elBtnCopyExcel) elBtnCopyExcel.classList.add("next-step-focus");
        if (elNextStepCue) elNextStepCue.textContent = "Step 3/3 → Table ready! Click Copy for Excel or Save .csv";
      } else {
        if (elBtnCopyOutput) elBtnCopyOutput.classList.add("next-step-focus");
        if (elNextStepCue) elNextStepCue.textContent = "Step 3/3 → Copied! Paste anywhere or Save .txt";
      }
      return;
    }

    if (elBtnAddImages) elBtnAddImages.classList.add("next-step-focus");
    if (elNextStepCue) elNextStepCue.textContent = "Step 1/3 → Add Images, PDF, Paste (Ctrl+V), or try Sample Note";
  }

  function setOutputFormat(fmt) {
    const cleanFmt =
      fmt === "table"
        ? "table"
        : fmt === "latex"
        ? "latex"
        : fmt === "markdown"
        ? "markdown"
        : "unicode";
    state.outputFormat = cleanFmt;
    state.extractedCurrentQueue = false;
    elFormatBtns.forEach((b) => b.classList.toggle("selected", b.getAttribute("data-format") === cleanFmt));
    if (elChkTableMode) elChkTableMode.checked = cleanFmt === "table";
    if (elChkMathLatex) elChkMathLatex.checked = cleanFmt === "latex";
    if (cleanFmt !== "unicode" && state.engine === "standard") {
      setEngine("vision");
    }
    window.MlpAuth?.savePrefs?.({ outputFormat: cleanFmt });
    updateGuidedFlow();
  }

  function updateCompareView() {
    const srcList = state.queue.length > 0
      ? state.queue.map((q) => ({ name: q.name, dataUrl: q.dataUrl }))
      : state.lastSnapshots;
    if (elBtnToggleCompare) {
      elBtnToggleCompare.style.display = srcList.length > 0 ? "inline-flex" : "none";
    }
    if (!elCompareWrap || !elCompareImg || !elCompareLabel) return;
    if (srcList.length === 0) {
      elCompareWrap.classList.remove("open");
      return;
    }
    state.compareIdx = Math.max(0, Math.min(state.compareIdx, srcList.length - 1));
    const cur = srcList[state.compareIdx];
    elCompareImg.src = cur.dataUrl;
    elCompareImg.alt = cur.name;
    elCompareLabel.textContent = `Reference (${state.compareIdx + 1}/${srcList.length}): ${cur.name}`;
    if (elBtnComparePrev) elBtnComparePrev.disabled = state.compareIdx <= 0;
    if (elBtnCompareNext) elBtnCompareNext.disabled = state.compareIdx >= srcList.length - 1;
  }

  function clearAlert() {
    elAlertBox.className = "alert-box";
    elAlertMsg.textContent = "";
    elAlertActions.innerHTML = "";
  }

  function showFriendlyAlert(message, type = "warn", actions = []) {
    elAlertBox.className = `alert-box active ${type === "error" ? "alert-error" : "alert-warn"}`;
    elAlertMsg.textContent = message;
    elAlertActions.innerHTML = "";
    for (const act of actions) {
      const btn = document.createElement("button");
      btn.type = "button";
      btn.className = act.primary ? "btn btn-sm btn-primary" : "btn btn-sm";
      btn.textContent = act.label;
      btn.addEventListener("click", act.onClick);
      elAlertActions.appendChild(btn);
    }
  }

  function updateQuotaUi() {
    const acctUser = window.MlpAuth?.getState?.()?.user;
    if (tabScopedGeminiKey) {
      elQuotaBadge.textContent = "Personal Key Active (Unlimited)";
      elQuotaBadge.className = "badge";
      elByokStatus.textContent = "Using your active Gemini key for unlimited batches.";
      elByokStatus.style.color = "var(--accent)";
      if (elByokInput) elByokInput.style.display = "none";
      if (elBtnSaveKey) {
        elBtnSaveKey.textContent = "Update Key";
        elBtnSaveKey.className = "btn btn-sm";
      }
      elBtnClearKey.style.display = "inline-flex";
      updateCompareView();
      updateGuidedFlow();
      return;
    }
    if (acctUser?.hasSavedKey) {
      elQuotaBadge.textContent = `Account Key Active (${acctUser.keyHint || "Saved"})`;
      elQuotaBadge.className = "badge";
      if (isEditingSavedKey) {
        elByokStatus.textContent = "Paste a new Gemini API key below to replace your saved key.";
        elByokStatus.style.color = "var(--text-secondary)";
        if (elByokInput) elByokInput.style.display = "block";
        if (elBtnSaveKey) {
          elBtnSaveKey.textContent = "Save New Key";
          elBtnSaveKey.className = "btn btn-sm btn-primary";
        }
        elBtnClearKey.style.display = "inline-flex";
        elBtnClearKey.textContent = "Cancel";
      } else {
        elByokStatus.textContent = `Encrypted key (${acctUser.keyHint || "Saved"}) active — no re-entry needed across sessions.`;
        elByokStatus.style.color = "var(--accent)";
        if (elByokInput) elByokInput.style.display = "none";
        if (elBtnSaveKey) {
          elBtnSaveKey.textContent = "Update Key";
          elBtnSaveKey.className = "btn btn-sm";
        }
        elBtnClearKey.style.display = "inline-flex";
        elBtnClearKey.textContent = "Remove Key";
      }
      if (elToggleByok && (elByokBar?.style.display === "none" || !elByokBar?.style.display)) {
        elToggleByok.textContent = "Key Active (Manage)";
      }
      updateCompareView();
      updateGuidedFlow();
      return;
    }

    isEditingSavedKey = false;
    if (elByokInput) elByokInput.style.display = "block";
    if (elBtnSaveKey) {
      elBtnSaveKey.textContent = "Save & Use Key";
      elBtnSaveKey.className = "btn btn-sm btn-primary";
    }
    elBtnClearKey.style.display = "none";
    elBtnClearKey.textContent = "Clear Key";
    elByokStatus.style.color = "var(--text-muted)";
    if (elToggleByok && (elByokBar?.style.display === "none" || !elByokBar?.style.display)) {
      elToggleByok.textContent = "Use your own Gemini key";
    }

    if (state.freeAiConfigured && state.remainingFree !== null) {
      elQuotaBadge.textContent = `${state.remainingFree}/${state.dailyLimit} Free Today`;
      elQuotaBadge.className = state.remainingFree > 0 ? "badge" : "badge badge-warn";
      elByokStatus.textContent = acctUser
        ? "Signed in! Paste your Gemini key below to encrypt & save it to your account for unlimited scans."
        : "Sign in required to save and use your own Gemini API key (free daily scans work without login).";
    } else {
      elQuotaBadge.textContent = "Free Daily Quota / Sign In for Key";
      elQuotaBadge.className = "badge";
      elByokStatus.textContent = acctUser
        ? "Signed in! Paste your Gemini key below to encrypt & save it to your account."
        : "Sign in required to use your own Gemini key.";
    }
    updateCompareView();
    updateGuidedFlow();
  }

  async function refreshHealth() {
    try {
      const res = await fetch("/api/health", { cache: "no-store" });
      if (!res.ok) return;
      const data = await res.json();
      state.freeAiConfigured = Boolean(data.freeAiConfigured);
      state.dailyLimit = Number(data.dailyLimit) || 5;
      if (typeof data.remaining === "number") {
        state.remainingFree = data.remaining;
      }
      updateQuotaUi();
    } catch {
      // Static local preview without Cloudflare Pages Functions active
      updateQuotaUi();
    }
  }

  function setEngine(mode, opts = {}) {
    const prevEngine = state.engine;
    state.engine = mode === "vision" ? "vision" : "standard";
    state.extractedCurrentQueue = false;
    if (prevEngine === "standard" && state.engine === "vision" && state.queue.length > 0 && !opts.confirmedCloudUpload) {
      state.hadStandardQueue = true;
      state.visionUploadConfirmed = false;
    } else if (opts.confirmedCloudUpload || state.engine === "standard") {
      state.visionUploadConfirmed = Boolean(opts.confirmedCloudUpload);
    }
    elEngineStd.classList.toggle("selected", state.engine === "standard");
    elEngineVision.classList.toggle("selected", state.engine === "vision");
    if (elEngineHint) {
      elEngineHint.textContent =
        state.engine === "vision"
          ? "AI Vision uploads images over HTTPS to Google Gemini (not stored on disk) for cursive notes, matrices & equations."
          : "Standard runs locally in your browser — up to 50 pages/batch PDF & printed text with zero uploads.";
    }
    if (elToggleByok) {
      elToggleByok.style.display = state.engine === "vision" ? "inline-flex" : "none";
      if (state.engine !== "vision") {
        elByokBar.style.display = "none";
        elToggleByok.textContent = "Use your own Gemini key";
      }
    } else {
      elByokBar.style.display = state.engine === "vision" ? "flex" : "none";
    }
    clearAlert();
    if (state.engine === "vision" && state.queue.length > 0 && state.hadStandardQueue && !state.visionUploadConfirmed) {
      showFriendlyAlert(
        "You queued files while in local Standard mode. AI Vision sends queued images over HTTPS to Google Gemini (not stored by MLPocr). Confirm before extracting or clear the queue.",
        "warn",
        [
          {
            label: "Confirm AI Vision Upload",
            primary: true,
            onClick: () => {
              state.visionUploadConfirmed = true;
              clearAlert();
              updateGuidedFlow();
            },
          },
          {
            label: "Keep Local (Standard)",
            onClick: () => setEngine("standard"),
          },
          {
            label: "Clear Queue",
            onClick: () => elBtnClearQueue.click(),
          },
        ]
      );
    }
    updateCompareView();
    updateGuidedFlow();
  }

  elEngineStd.addEventListener("click", () => setEngine("standard"));
  elEngineVision.addEventListener("click", () => setEngine("vision"));
  elFormatBtns.forEach((btn) => {
    btn.addEventListener("click", () => setOutputFormat(btn.getAttribute("data-format")));
  });
  if (elBtnToggleOptions && elAdvOptionsRow) {
    elBtnToggleOptions.addEventListener("click", () => {
      const open = elAdvOptionsRow.style.display === "none" || !elAdvOptionsRow.style.display;
      elAdvOptionsRow.style.display = open ? "flex" : "none";
      elBtnToggleOptions.textContent = open ? "Options ▴" : "Options ▾";
      elBtnToggleOptions.setAttribute("aria-expanded", String(open));
    });
  }
  if (elBtnToggleCompare && elCompareWrap) {
    elBtnToggleCompare.addEventListener("click", () => {
      elCompareWrap.classList.toggle("open");
      updateCompareView();
    });
  }
  if (elBtnComparePrev) {
    elBtnComparePrev.addEventListener("click", () => {
      state.compareIdx = Math.max(0, state.compareIdx - 1);
      updateCompareView();
    });
  }
  if (elBtnCompareNext) {
    elBtnCompareNext.addEventListener("click", () => {
      state.compareIdx += 1;
      updateCompareView();
    });
  }
  if (elChkMathLatex) {
    elChkMathLatex.addEventListener("change", () => {
      setOutputFormat(elChkMathLatex.checked ? "latex" : "unicode");
    });
  }
  if (elChkTableMode) {
    elChkTableMode.addEventListener("change", () => {
      setOutputFormat(elChkTableMode.checked ? "table" : "unicode");
    });
  }

  elBtnSaveKey.addEventListener("click", async () => {
    const acctUser = window.MlpAuth?.getState?.()?.user;
    if (!acctUser) {
      window.MlpAuth?.openModal?.({
        pendingOpenByok: true,
        gateMessage: "Sign in with Google or Email (3 sec) to save & use your own Gemini API key.",
      });
      return;
    }
    if (acctUser.hasSavedKey && !isEditingSavedKey) {
      isEditingSavedKey = true;
      elByokInput.value = "";
      updateQuotaUi();
      elByokInput.focus();
      return;
    }
    const k = (elByokInput.value || "").trim();
    if (!k) {
      showFriendlyAlert(
        "Paste your Gemini API key first, or leave it blank to use the built-in free daily quota.",
        "warn"
      );
      return;
    }
    elBtnSaveKey.disabled = true;
    const origText = elBtnSaveKey.textContent;
    elBtnSaveKey.textContent = "Saving…";
    try {
      const res = await window.MlpAuth.saveGeminiKey(k);
      if (res?.ok) {
        tabScopedGeminiKey = "";
        tabCachedModels = [];
        isEditingSavedKey = false;
        elByokInput.value = "";
        clearAlert();
        updateQuotaUi();
      } else {
        showFriendlyAlert(res?.error || "Could not save Gemini key to your account.", "error");
      }
    } catch {
      showFriendlyAlert("Network error while saving your Gemini key.", "error");
    } finally {
      elBtnSaveKey.disabled = false;
      elBtnSaveKey.textContent = origText;
    }
  });

  elBtnClearKey.addEventListener("click", async () => {
    if (isEditingSavedKey) {
      isEditingSavedKey = false;
      elByokInput.value = "";
      clearAlert();
      updateQuotaUi();
      return;
    }
    tabScopedGeminiKey = "";
    tabCachedModels = [];
    isEditingSavedKey = false;
    elByokInput.value = "";
    const acctUser = window.MlpAuth?.getState?.()?.user;
    if (acctUser?.hasSavedKey && window.MlpAuth?.clearGeminiKey) {
      await window.MlpAuth.clearGeminiKey();
    }
    clearAlert();
    updateQuotaUi();
  });

  function updateQueueUi() {
    const count = state.queue.length;
    state.extractedCurrentQueue = false;
    if (count === 0) {
      state.hadStandardQueue = false;
      state.visionUploadConfirmed = false;
    } else if (state.engine === "standard") {
      state.hadStandardQueue = true;
      state.visionUploadConfirmed = false;
    }
    elQueueBadge.textContent = `Queued: ${count}`;
    elSelectionBanner.classList.toggle("has-items", count > 0);
    if (count === 0) {
      elSelectionText.textContent = "No images queued yet — drop files, paste (Ctrl+V), or load a PDF.";
    } else if (count === 1) {
      elSelectionText.textContent = `Selected 1 item: ${state.queue[0].name}`;
    } else {
      elSelectionText.textContent = `Selected ${count} items — first: ${state.queue[0].name}`;
    }

    elThumbStrip.innerHTML = "";
    state.queue.forEach((item, idx) => {
      const card = document.createElement("div");
      card.className = "thumb-item";

      const img = document.createElement("img");
      img.src = item.dataUrl;
      img.alt = item.name;

      const cap = document.createElement("span");
      cap.textContent = item.name;
      cap.title = item.name;

      const rm = document.createElement("button");
      rm.type = "button";
      rm.className = "thumb-remove";
      rm.textContent = "×";
      rm.title = `Remove ${item.name}`;
      rm.addEventListener("click", () => {
        state.queue.splice(idx, 1);
        updateQueueUi();
      });

      card.appendChild(img);
      card.appendChild(cap);
      card.appendChild(rm);
      elThumbStrip.appendChild(card);
    });
    updateCompareView();
    updateGuidedFlow();
  }

  function loadImageFromFile(file, labelOverride) {
    return new Promise((resolve, reject) => {
      const reader = new FileReader();
      reader.onerror = () => reject(new Error(`Could not read ${file.name || "image"}.`));
      reader.onload = () => {
        const img = new Image();
        img.onerror = () => reject(new Error(`Unsupported or corrupted image: ${file.name || "clip"}`));
        img.onload = () => {
          resolve({
            id: `${Date.now()}-${Math.random().toString(16).slice(2)}`,
            name: labelOverride || file.name || `Clipboard-${state.queue.length + 1}.png`,
            dataUrl: String(reader.result),
            width: img.naturalWidth,
            height: img.naturalHeight,
          });
        };
        img.src = String(reader.result);
      };
      reader.readAsDataURL(file);
    });
  }

  async function enqueueImageFiles(fileList) {
    clearAlert();
    const files = Array.from(fileList || []).filter((f) => f.type.startsWith("image/"));
    if (files.length === 0) return;

    const maxAdd = Math.max(0, 50 - state.queue.length);
    if (maxAdd === 0) {
      showFriendlyAlert("Queue is limited to 50 items per batch in the web editor.", "warn");
      return;
    }

    for (const f of files.slice(0, maxAdd)) {
      try {
        const entry = await loadImageFromFile(f);
        state.queue.push(entry);
      } catch (err) {
        showFriendlyAlert(err.message, "error");
      }
    }
    updateQueueUi();
  }

  async function enqueuePdfFile(file) {
    clearAlert();
    if (!file) return;
    if (!window.pdfjsLib) {
      showFriendlyAlert(
        "PDF renderer is still loading from CDN. Please try again in 2 seconds.",
        "warn"
      );
      return;
    }

    setProgress(true, 10, `Rendering PDF pages from ${file.name}...`);
    try {
      const buffer = await file.arrayBuffer();
      const pdf = await window.pdfjsLib.getDocument({ data: buffer }).promise;
      const total = Math.min(pdf.numPages, Math.max(1, 50 - state.queue.length));
      if (pdf.numPages > total) {
        showFriendlyAlert(
          `Loaded first ${total} pages of ${file.name} (web queue cap is 50 items). For huge PDFs, install the MLPocr Windows/Android app!`,
          "warn"
        );
      }

      for (let p = 1; p <= total; p++) {
        setProgress(true, Math.round((p / total) * 100), `Rendering PDF page ${p} of ${total}...`);
        const page = await pdf.getPage(p);
        const viewport = page.getViewport({ scale: 2.0 });
        const canvas = document.createElement("canvas");
        canvas.width = Math.max(1, Math.round(viewport.width));
        canvas.height = Math.max(1, Math.round(viewport.height));
        const ctx = canvas.getContext("2d", { alpha: false });
        ctx.fillStyle = "#ffffff";
        ctx.fillRect(0, 0, canvas.width, canvas.height);
        await page.render({ canvasContext: ctx, viewport }).promise;
        state.queue.push({
          id: `${Date.now()}-pdf-${p}`,
          name: `${file.name} (p.${p})`,
          dataUrl: canvas.toDataURL("image/png"),
          width: canvas.width,
          height: canvas.height,
        });
      }
      updateQueueUi();
    } catch (err) {
      showFriendlyAlert(
        `Could not open PDF (${file.name}). Ensure it is not password-protected or corrupted.`,
        "error"
      );
    } finally {
      setProgress(false, 0, "");
    }
  }

  elBtnAddImages.addEventListener("click", () => elFileImages.click());
  elBtnAddPdf.addEventListener("click", () => elFilePdf.click());

  elFileImages.addEventListener("change", async (e) => {
    await enqueueImageFiles(e.target.files);
    e.target.value = "";
  });

  elFilePdf.addEventListener("change", async (e) => {
    const file = e.target.files && e.target.files[0];
    if (file) await enqueuePdfFile(file);
    e.target.value = "";
  });

  elBtnClearQueue.addEventListener("click", () => {
    state.queue = [];
    clearAlert();
    updateQueueUi();
  });

  if (elBtnLoadSample) {
    elBtnLoadSample.addEventListener("click", async () => {
      clearAlert();
      // Handwritten sample reads accurately in AI Vision; switch cleanly for a great first-time demo
      setEngine("vision", { confirmedCloudUpload: true });
      try {
        const resp = await fetch("/assets/img/sample-handwriting.webp");
        if (!resp.ok) throw new Error("Sample unavailable");
        const blob = await resp.blob();
        const entry = await loadImageFromFile(blob, "sample-handwriting-note.webp");
        state.queue.push(entry);
        updateQueueUi();
        showFriendlyAlert("Handwritten sample loaded — switched to AI Vision for accurate reading. Click 'Extract & Copy Text'.", "warn");
        return;
      } catch {
        // Fallback canvas if offline without cached asset
      }
      const canvas = document.createElement("canvas");
      canvas.width = 960;
      canvas.height = 620;
      const ctx = canvas.getContext("2d");
      ctx.fillStyle = "#faf7ef";
      ctx.fillRect(0, 0, canvas.width, canvas.height);
      ctx.fillStyle = "#1e3a8a";
      ctx.font = "28px Segoe Print, Georgia, serif";
      ctx.fillText("Hello loverlies! Sample handwriting note.", 72, 140);
      state.queue.push({
        id: `sample-${Date.now()}`,
        name: "sample-handwriting-note.png",
        dataUrl: canvas.toDataURL("image/png"),
        width: canvas.width,
        height: canvas.height,
      });
      updateQueueUi();
      showFriendlyAlert("Sample note loaded — switched to AI Vision. Click 'Extract & Copy Text'.", "warn");
    });
  }

  // Drag & Drop
  ["dragenter", "dragover"].forEach((ev) => {
    elDropzone.addEventListener(ev, (e) => {
      e.preventDefault();
      elDropzone.classList.add("dragover");
    });
  });
  ["dragleave", "drop"].forEach((ev) => {
    elDropzone.addEventListener(ev, (e) => {
      e.preventDefault();
      elDropzone.classList.remove("dragover");
    });
  });
  elDropzone.addEventListener("drop", async (e) => {
    const files = Array.from(e.dataTransfer?.files || []);
    const pdfs = files.filter((f) => f.type === "application/pdf" || /\.pdf$/i.test(f.name));
    const imgs = files.filter((f) => f.type.startsWith("image/"));
    if (imgs.length) await enqueueImageFiles(imgs);
    for (const pdf of pdfs) await enqueuePdfFile(pdf);
  });

  // Clipboard Paste (Ctrl+V & Button)
  window.addEventListener("paste", async (e) => {
    const items = Array.from(e.clipboardData?.items || []);
    const imageFiles = [];
    for (const it of items) {
      if (it.type && it.type.startsWith("image/")) {
        const blob = it.getAsFile();
        if (blob) imageFiles.push(blob);
      }
    }
    if (imageFiles.length > 0) {
      e.preventDefault();
      await enqueueImageFiles(imageFiles);
    }
  });

  elBtnPaste.addEventListener("click", async () => {
    clearAlert();
    if (!navigator.clipboard || !navigator.clipboard.read) {
      showFriendlyAlert(
        "Direct Clipboard button is blocked by this browser. Press Ctrl+V anywhere on the page to paste an image!",
        "warn"
      );
      return;
    }
    try {
      const clipItems = await navigator.clipboard.read();
      let added = 0;
      for (const item of clipItems) {
        const imgType = item.types.find((t) => t.startsWith("image/"));
        if (imgType) {
          const blob = await item.getType(imgType);
          const entry = await loadImageFromFile(blob, `Clipboard-${state.queue.length + 1}.png`);
          state.queue.push(entry);
          added++;
        }
      }
      if (added === 0) {
        showFriendlyAlert(
          "No image found in clipboard right now. Copy a screenshot or image first, or press Ctrl+V.",
          "warn"
        );
      } else {
        updateQueueUi();
      }
    } catch {
      showFriendlyAlert(
        "Clipboard permission denied — simply press Ctrl+V on your keyboard to paste!",
        "warn"
      );
    }
  });

  function setProgress(active, pct, label) {
    elProgressWrap.classList.toggle("active", Boolean(active));
    elProgressFill.style.width = `${Math.max(0, Math.min(100, pct || 0))}%`;
    elProgressLabel.textContent = label || "";
  }

  /**
   * Renders an image onto a canvas with optional Boost Faded Ink (local contrast flattening)
   * and scaling, returning a dataUrl cleanly.
   */
  function preprocessCanvas(
    dataUrl,
    { boostInk, maxSide, upscale2x, outputMime = "image/jpeg", quality = 0.85, returnMeta = false }
  ) {
    return new Promise((resolve, reject) => {
      const img = new Image();
      img.onerror = () => reject(new Error("Failed to decode image for preprocessing."));
      img.onload = () => {
        let w = img.naturalWidth;
        let h = img.naturalHeight;
        if (upscale2x && Math.max(w, h) < 2000) {
          w *= 2;
          h *= 2;
        }
        if (maxSide && Math.max(w, h) > maxSide) {
          const ratio = maxSide / Math.max(w, h);
          w = Math.max(1, Math.round(w * ratio));
          h = Math.max(1, Math.round(h * ratio));
        }

        const canvas = document.createElement("canvas");
        canvas.width = w;
        canvas.height = h;
        const ctx = canvas.getContext("2d", { willReadFrequently: Boolean(boostInk) });
        ctx.imageSmoothingEnabled = true;
        ctx.imageSmoothingQuality = "high";
        ctx.fillStyle = "#ffffff";
        ctx.fillRect(0, 0, w, h);
        ctx.drawImage(img, 0, 0, w, h);

        if (boostInk) {
          const frame = ctx.getImageData(0, 0, w, h);
          const d = frame.data;
          // Mild illumination normalization that preserves faint colored pen ink instead of harsh clipping
          const sw = Math.max(8, Math.round(w / 16));
          const sh = Math.max(8, Math.round(h / 16));
          const bgCanvas = document.createElement("canvas");
          bgCanvas.width = sw;
          bgCanvas.height = sh;
          const bctx = bgCanvas.getContext("2d");
          bctx.drawImage(canvas, 0, 0, sw, sh);

          const upBg = document.createElement("canvas");
          upBg.width = w;
          upBg.height = h;
          const uctx = upBg.getContext("2d");
          uctx.drawImage(bgCanvas, 0, 0, w, h);
          const bgData = uctx.getImageData(0, 0, w, h).data;

          for (let i = 0; i < d.length; i += 4) {
            const bgLum = Math.max(40, 0.299 * bgData[i] + 0.587 * bgData[i + 1] + 0.114 * bgData[i + 2]);
            const scale = Math.min(1.65, 240 / bgLum);
            // Lift shadow evenly while retaining color channel contrast (red/blue/green ink)
            for (let c = 0; c < 3; c++) {
              const lifted = Math.min(255, d[i + c] * scale);
              const contrasted = lifted < 215 ? Math.max(0, (lifted - 14) * 1.07) : lifted;
              d[i + c] = Math.round(contrasted);
            }
          }
          ctx.putImageData(frame, 0, 0);
        }

        const outDataUrl = canvas.toDataURL(outputMime, quality);
        resolve(returnMeta ? { dataUrl: outDataUrl, width: canvas.width, height: canvas.height } : outDataUrl);
      };
      img.src = dataUrl;
    });
  }

  async function decodeQrAndBarcodesFromDataUrl(dataUrl) {
    return new Promise((resolve) => {
      const img = new Image();
      img.onerror = () => resolve([]);
      img.onload = async () => {
        try {
          const maxSide = 1600;
          const scale = Math.min(1, maxSide / Math.max(img.width || 1, img.height || 1));
          const w = Math.max(1, Math.round((img.width || 1) * scale));
          const h = Math.max(1, Math.round((img.height || 1) * scale));
          const canvas = document.createElement("canvas");
          canvas.width = w;
          canvas.height = h;
          const ctx = canvas.getContext("2d", { willReadFrequently: true });
          ctx.fillStyle = "#ffffff";
          ctx.fillRect(0, 0, w, h);
          ctx.drawImage(img, 0, 0, w, h);

          const found = [];
          const seen = new Set();
          const addHit = (fmt, val) => {
            const clean = String(val || "").trim();
            if (!clean) return;
            const normFmt = String(fmt || "QR_CODE").toUpperCase();
            const key = `${normFmt}|${clean}`;
            if (!seen.has(key)) {
              seen.add(key);
              found.push(`[${normFmt}] ${clean}`);
            }
          };

          if (typeof window.BarcodeDetector === "function") {
            try {
              const supported = typeof window.BarcodeDetector.getSupportedFormats === "function"
                ? await window.BarcodeDetector.getSupportedFormats()
                : ["qr_code", "ean_13", "upc_a", "code_128", "data_matrix", "aztec", "pdf417"];
              if (Array.isArray(supported) && supported.length > 0) {
                const detector = new window.BarcodeDetector({ formats: supported });
                const codes = await detector.detect(canvas);
                for (const c of codes || []) {
                  if (c && c.rawValue) addHit(c.format || "BARCODE", c.rawValue);
                }
              }
            } catch {
              // Fall back cleanly to bundled jsQR
            }
          }

          if (typeof window.jsQR === "function") {
            try {
              const frame = ctx.getImageData(0, 0, w, h);
              const qr = window.jsQR(frame.data, w, h, { inversionAttempts: "attemptBoth" });
              if (qr && qr.data) addHit("QR_CODE", qr.data);
            } catch {
              // Ignore jsQR failure
            }
          }
          resolve(found);
        } catch {
          resolve([]);
        }
      };
      img.src = dataUrl;
    });
  }

  async function runStandardTesseract(dataUrl, label) {
    if (!window.Tesseract) {
      throw new Error("Offline print OCR library is still loading. Check internet once and retry.");
    }
    const rawLang = getSelectedOcrLangCode();
    const tessLang = rawLang === "Auto" ? "eng" : rawLang;
    if (!tesseractWorker || tesseractWorkerLang !== tessLang) {
      if (tesseractWorker) {
        try { await tesseractWorker.terminate(); } catch {}
        tesseractWorker = null;
      }
      const langTitle = TESSERACT_LANG_LABELS[tessLang] || tessLang;
      setProgress(true, 15, `Loading offline ${langTitle} OCR pack...`);
      tesseractWorker = await window.Tesseract.createWorker(tessLang);
      tesseractWorkerLang = tessLang;
    }
    const prep = await preprocessCanvas(dataUrl, {
      boostInk: elChkBoostInk.checked,
      upscale2x: elChkUpscale.checked,
      maxSide: 3200,
      outputMime: "image/png",
      returnMeta: true,
    });
    const result = await tesseractWorker.recognize(prep.dataUrl);
    const words = Array.isArray(result?.data?.words)
      ? result.data.words
          .filter((w) => w && String(w.text || "").trim() && w.bbox)
          .map((w) => ({ text: String(w.text).trim(), bbox: w.bbox }))
      : [];
    return {
      text: normalizeMathGlitches((result?.data?.text || "").trim()),
      words,
      width: prep.width,
      height: prep.height,
    };
  }

  function rankModelsLocal(rawNames) {
    const excluded =
      /(-tts|-image|nano-banana|lyria|robotics|computer-use|deep-research|transcribe|antigravity|embedding|aqa|imagen|veo)/i;
    const scored = [];
    for (const raw of rawNames || []) {
      const id = String(raw || "").replace(/^models\//, "").trim().toLowerCase();
      if (!id || excluded.test(id) || !/^(gemini|gemma)/.test(id)) continue;
      let ver = 0;
      const m = id.match(/(\d+)(?:\.(\d+))?/);
      if (m) ver = parseInt(m[1], 10) * 100 + (m[2] ? parseInt(m[2], 10) : 0);
      let s = 0;
    if (id === "gemini-flash-lite-latest") s = 1_000_000;
    else if (id === "gemini-flash-latest") s = 990_000;
    else if (/^gemini-.*flash-lite/.test(id) && !/(preview|omni)/.test(id)) s = 810_000 + ver * 20;
    else if (/^gemini-.*flash/.test(id) && !/(preview|omni)/.test(id)) s = 800_000 + ver * 20;
    else if (/^gemini-.*flash/.test(id) && !/omni/.test(id)) s = 600_000 + ver * 20;
    else if (id === "gemini-pro-latest") s = 550_000;
    else if (id.startsWith("gemini-")) s = 400_000 + ver * 20;
    if (s > 0) scored.push({ id, s });
  }
  scored.sort((a, b) => b.s - a.s || a.id.localeCompare(b.id));
  const list = [];
  for (const item of scored) if (!list.includes(item.id)) list.push(item.id);
  for (const fb of ["gemini-flash-lite-latest", "gemini-flash-latest", "gemini-2.5-flash-lite", "gemini-2.5-flash"]) {
    if (!list.includes(fb)) list.push(fb);
  }
  return list.slice(0, 6);
}

function extractGeminiTextLocal(data) {
  const parts = data?.candidates?.[0]?.content?.parts;
  if (!Array.isArray(parts)) return "";
  return parts
    .filter((p) => !p?.thought && typeof p?.text === "string")
    .map((p) => p.text)
    .join("")
    .trim();
}

  async function runDirectTabGemini(jpegDataUrl) {
    const modelsToTry =
      tabCachedModels.length > 0 ? tabCachedModels : ["gemini-flash-lite-latest", "gemini-flash-latest"];

    const base64 = jpegDataUrl.replace(/^data:[^;]+;base64,/, "");
    const mathFormat = getSelectedMathFormat();
    const sourceLang = TESSERACT_LANG_LABELS[getSelectedOcrLangCode()] || getSelectedOcrLangCode();
    const translateTo = getSelectedTranslateTo();
    const contents = [
      {
        parts: [
          { text: getOcrPrompt(mathFormat, sourceLang, translateTo) },
          { inline_data: { mime_type: "image/jpeg", data: base64 } },
        ],
      },
    ];

    async function attemptList(list) {
      let lastMsg = "Could not transcribe image using your Gemini API key.";
      for (const model of list) {
        const cfg = { temperature: 0.1, maxOutputTokens: 8192 };
        if (model.includes("2.5")) cfg.thinkingConfig = { thinkingBudget: 0 };
        else if (/gemini-3\./.test(model)) cfg.thinkingConfig = { thinkingLevel: "minimal" };

        const resp = await fetch(
          `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(
            model
          )}:generateContent?key=${encodeURIComponent(tabScopedGeminiKey)}`,
          {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify({ contents, generationConfig: cfg }),
          }
        );

        if (resp.ok) {
          const data = await resp.json();
          tabCachedModels = [model, ...list.filter((m) => m !== model)];
          const rawOut = extractGeminiTextLocal(data);
          return {
            ok: true,
            text:
              mathFormat === "latex"
                ? rawOut
                : mathFormat === "markdown"
                ? formatMarkdownNote(rawOut)
                : convertLatexMathToUnicode(rawOut),
          };
        }
        if (resp.status === 401 || resp.status === 403) {
          throw new Error(
            "Your Gemini API key was rejected by Google (401/403). Double-check the key in this tab."
          );
        }
        if (resp.status === 429) {
          lastMsg = "Your Gemini API key hit its per-minute rate limit (429). Wait 30 seconds and retry.";
        }
      }
      return { ok: false, error: lastMsg };
    }

    const fast = await attemptList(modelsToTry);
    if (fast.ok) return fast.text;

    if (tabCachedModels.length === 0) {
      let names = [];
      try {
        const lr = await fetch(
          `https://generativelanguage.googleapis.com/v1beta/models?key=${encodeURIComponent(
            tabScopedGeminiKey
          )}`
        );
        if (lr.ok) {
          const ld = await lr.json();
          names = (ld.models || [])
            .filter((m) => (m.supportedGenerationMethods || []).includes("generateContent"))
            .map((m) => m.name);
        }
      } catch {}
      tabCachedModels = rankModelsLocal(names);
      const fb = await attemptList(tabCachedModels);
      if (fb.ok) return fb.text;
      throw new Error(fb.error);
    }
    throw new Error(fast.error);
  }

  async function runServerFreeAi(jpegDataUrl) {
    const base64 = jpegDataUrl.replace(/^data:[^;]+;base64,/, "");
    const acctUser = window.MlpAuth?.getState?.()?.user;
    const mathFormat = getSelectedMathFormat();
    const sourceLang = TESSERACT_LANG_LABELS[getSelectedOcrLangCode()] || getSelectedOcrLangCode();
    const translateTo = getSelectedTranslateTo();
    const resp = await fetch("/api/ocr", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        imageBase64: base64,
        mimeType: "image/jpeg",
        mathFormat,
        sourceLang,
        translateTo,
        useSavedAccountKey: Boolean(acctUser?.hasSavedKey),
      }),
    });

    const data = await resp.json().catch(() => ({}));
    if (typeof data.remaining === "number") {
      state.remainingFree = data.remaining;
      state.dailyLimit = Number(data.dailyLimit) || state.dailyLimit;
      updateQuotaUi();
    }

    if (!resp.ok) {
      const err = new Error(data.error || `AI Vision server returned error (${resp.status}).`);
      err.code = data.code || (resp.status === 429 ? "QUOTA_EXCEEDED" : "");
      throw err;
    }
    if (mathFormat === "latex") return String(data.text || "").trim();
    if (mathFormat === "markdown") return formatMarkdownNote(String(data.text || ""));
    return convertLatexMathToUnicode(String(data.text || ""));
  }

  async function runVisionForItem(dataUrl) {
    // Skip heavy per-pixel JS loop for AI Vision (Gemini reads natural lighting natively & avoids 1-2s CPU stall)
    const compressed = await preprocessCanvas(dataUrl, {
      boostInk: false,
      upscale2x: false,
      maxSide: 1440,
      outputMime: "image/jpeg",
      quality: 0.85,
      returnMeta: true,
    });

    const text = tabScopedGeminiKey
      ? await runDirectTabGemini(compressed.dataUrl)
      : await runServerFreeAi(compressed.dataUrl);
    return {
      text,
      words: [],
      width: compressed.width,
      height: compressed.height,
    };
  }

  function updateOutputStats() {
    const val = elOutput.value || "";
    const lines = val ? val.split(/\r?\n/).length : 0;
    elOutputMeta.textContent = `${val.length} chars • ${lines} lines`;
  }

  elOutput.addEventListener("input", updateOutputStats);

  elBtnRunOcr.addEventListener("click", async () => {
    if (state.isProcessing) return;
    clearAlert();

    if (state.queue.length === 0) {
      showFriendlyAlert(
        "Your queue is empty! Add photos, paste a screenshot (Ctrl+V), or load a PDF first.",
        "warn",
        [
          { label: "Add Images", primary: true, onClick: () => elFileImages.click() },
          { label: "Load PDF", onClick: () => elFilePdf.click() },
        ]
      );
      return;
    }

    if (state.engine === "vision" && state.hadStandardQueue && !state.visionUploadConfirmed) {
      showFriendlyAlert(
        "Confirm before uploading: queued image(s) were added in local Standard mode. AI Vision sends them over HTTPS to Google Gemini (not stored on disk).",
        "warn",
        [
          {
            label: "Confirm & Extract with AI Vision",
            primary: true,
            onClick: () => {
              state.visionUploadConfirmed = true;
              clearAlert();
              elBtnRunOcr.click();
            },
          },
          {
            label: "Switch Back to Local Standard",
            onClick: () => setEngine("standard"),
          },
        ]
      );
      return;
    }

    const wantsTranslate = getSelectedTranslateTo() !== "Off";
    if (state.engine === "standard" && wantsTranslate) {
      setEngine("vision", { confirmedCloudUpload: true });
    }
    state.lastSnapshots = state.queue.map((q) => ({ name: q.name, dataUrl: q.dataUrl }));
    state.compareIdx = 0;
    updateCompareView();

    state.isProcessing = true;
    elBtnRunOcr.disabled = true;
    const chunks = [];
    const total = state.queue.length;
    let firstErr = null;

    try {
      for (let i = 0; i < total; i++) {
        const item = state.queue[i];
        setProgress(
          true,
          Math.round(((i + 0.5) / total) * 100),
          `Extracting text (${i + 1}/${total}): ${item.name}`
        );
        try {
          const ocrRes =
            state.engine === "vision"
              ? await runVisionForItem(item.dataUrl)
              : await runStandardTesseract(item.dataUrl, item.name);
          let text = typeof ocrRes === "string" ? ocrRes : String(ocrRes?.text || "");
          if (state.lastSnapshots[i] && ocrRes && typeof ocrRes === "object") {
            state.lastSnapshots[i].ocrText = text;
            state.lastSnapshots[i].words = Array.isArray(ocrRes.words) ? ocrRes.words : [];
            state.lastSnapshots[i].ocrWidth = ocrRes.width || 0;
            state.lastSnapshots[i].ocrHeight = ocrRes.height || 0;
          }
          if (!elChkScanQr || elChkScanQr.checked) {
            const qrHits = await decodeQrAndBarcodesFromDataUrl(item.dataUrl);
            if (qrHits.length > 0) {
              const qrBlock = `[QR / Barcode Detected]\n${qrHits.join("\n")}`;
              text = text ? `${text.trimEnd()}\n\n${qrBlock}` : qrBlock;
            }
          }

          if (text) {
            if (elChkPageLabels.checked) {
              chunks.push(`===== ${item.name} =====\n${text}`);
            } else {
              chunks.push(text);
            }
          }
        } catch (err) {
          firstErr = err;
          break;
        }
      }

      if (chunks.length > 0) {
        elOutput.value = chunks.join("\n\n");
        updateOutputStats();
        if (!firstErr) {
          state.extractedCurrentQueue = true;
        }
        try {
          await navigator.clipboard.writeText(elOutput.value);
        } catch {
          // Clipboard write optional if focus was lost
        }
      }

      if (firstErr) {
        const actions = [
          {
            label: "Use Unlimited Offline Print",
            primary: true,
            onClick: () => {
              setEngine("standard");
              clearAlert();
            },
          },
        ];
        if (!tabScopedGeminiKey && !window.MlpAuth?.getState?.()?.user?.hasSavedKey) {
          actions.push({
            label: window.MlpAuth?.getState?.()?.user
              ? "Save My Own Gemini Key"
              : "Sign In to Use Own Key",
            onClick: () => {
              setEngine("vision");
              if (!window.MlpAuth?.getState?.()?.user) {
                window.MlpAuth?.openModal?.({
                  pendingOpenByok: true,
                  gateMessage:
                    "Sign in with Google or Email (3 sec) to save & use your own Gemini API key.",
                });
                return;
              }
              elByokBar.style.display = "flex";
              if (elToggleByok) elToggleByok.textContent = "Hide custom key";
              elByokInput.focus();
            },
          });
        }
        showFriendlyAlert(firstErr.message, "error", actions);
      } else if (chunks.length === 0) {
        showFriendlyAlert(
          state.engine === "standard"
            ? "No readable printed text found. For handwritten notes or math equations, switch engine to AI Vision!"
            : "No readable text found in the uploaded image(s).",
          "warn",
          state.engine === "standard"
            ? [
                {
                  label: "Try AI Vision",
                  primary: true,
                  onClick: () => {
                    setEngine("vision");
                    clearAlert();
                  },
                },
              ]
            : []
        );
      } else if (state.engine === "standard" && looksLikeMathOrMatrix(elOutput.value)) {
        showFriendlyAlert(
          "Math equation or matrix layout detected! Offline Print splits 2D matrices/superscripts — switch to AI Vision for exact Visual Unicode or LaTeX output.",
          "warn",
          [
            {
              label: "Re-run with AI Vision (Visual Math)",
              primary: true,
              onClick: () => {
                setOutputFormat("unicode");
                setEngine("vision", { confirmedCloudUpload: true });
                clearAlert();
                elBtnRunOcr.click();
              },
            },
            {
              label: "Use LaTeX & Re-run (Word / Notion)",
              onClick: () => {
                setOutputFormat("latex");
                setEngine("vision", { confirmedCloudUpload: true });
                clearAlert();
                elBtnRunOcr.click();
              },
            },
          ]
        );
      }
    } finally {
      state.isProcessing = false;
      elBtnRunOcr.disabled = false;
      setProgress(false, 0, "");
      updateGuidedFlow();
    }
  });

  if (elBtnWhatsNewWeb && elWhatsNewDrawer) {
    elBtnWhatsNewWeb.addEventListener("click", () => {
      elWhatsNewDrawer.classList.toggle("open");
    });
  }

  document.addEventListener("keydown", (e) => {
    if (e.ctrlKey && e.key === "Enter" && !state.isProcessing && state.queue.length > 0) {
      e.preventDefault();
      elBtnRunOcr.click();
    } else if (e.key === "Escape" && elWhatsNewDrawer && elWhatsNewDrawer.classList.contains("open")) {
      elWhatsNewDrawer.classList.remove("open");
    }
  });

  elOutput.addEventListener("input", () => {
    updateOutputStats();
    updateCompareView();
    updateGuidedFlow();
  });

  elBtnCleanText.addEventListener("click", () => {
    elOutput.value = cleanExtractedText(elOutput.value || "");
    updateOutputStats();
    updateGuidedFlow();
  });

  if (elBtnClearOutput) {
    elBtnClearOutput.addEventListener("click", () => {
      elOutput.value = "";
      updateOutputStats();
      updateGuidedFlow();
    });
  }

  elBtnCopyOutput.addEventListener("click", async () => {
    if (!elOutput.value.trim()) return;
    try {
      await navigator.clipboard.writeText(elOutput.value);
      elBtnCopyOutput.textContent = "Copied!";
      setTimeout(() => (elBtnCopyOutput.textContent = "Copy All"), 1400);
    } catch {
      elOutput.select();
      document.execCommand("copy");
    }
  });

  if (elBtnCopyExcel) {
    elBtnCopyExcel.addEventListener("click", async () => {
      const tsv = convertTextToDelimited(elOutput.value || "", "tsv");
      if (!tsv) return;
      try {
        await navigator.clipboard.writeText(tsv);
        elBtnCopyExcel.textContent = "Copied Excel!";
        setTimeout(() => (elBtnCopyExcel.textContent = "Copy for Excel"), 1400);
      } catch {}
    });
  }

  if (elBtnDownloadCsv) {
    elBtnDownloadCsv.addEventListener("click", () => {
      const csv = convertTextToDelimited(elOutput.value || "", "csv");
      if (!csv) return;
      const blob = new Blob(["\uFEFF" + csv], { type: "text/csv;charset=utf-8" });
      const url = URL.createObjectURL(blob);
      const a = document.createElement("a");
      a.href = url;
      a.download = `mlpocr-table-${new Date().toISOString().slice(0, 10)}.csv`;
      document.body.appendChild(a);
      a.click();
      a.remove();
      URL.revokeObjectURL(url);
    });
  }

  function toWinAnsiSafe(str) {
    return String(str || "")
      .replace(/[\u2018\u2019]/g, "'")
      .replace(/[\u201C\u201D]/g, '"')
      .replace(/[\u2013\u2014]/g, "-")
      .replace(/\u2026/g, "...")
      .replace(/[\u2022\u25E6\u25AA\u25CF]/g, "-")
      .replace(/\u00B2/g, "^2")
      .replace(/\u00B3/g, "^3")
      .replace(/\u00B1/g, "+-")
      .replace(/\u00D7/g, "x")
      .replace(/\u00F7/g, "/")
      .replace(/\u2264/g, "<=")
      .replace(/\u2265/g, ">=")
      .replace(/\u2260/g, "!=")
      .replace(/\u2192/g, "->")
      .replace(/\u21D2/g, "=>")
      .replace(/[^\x20-\xFF]/g, " ")
      .replace(/[ \t]+/g, " ")
      .trim();
  }

  function dataUrlToUint8Array(dataUrl) {
    const b64 = String(dataUrl || "").split(",")[1] || "";
    const bin = atob(b64);
    const bytes = new Uint8Array(bin.length);
    for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
    return bytes;
  }

  async function buildSearchablePdfBytes(snapshots) {
    if (!window.PDFLib) {
      throw new Error("Searchable PDF library is still loading. Check internet once and try again.");
    }
    const { PDFDocument, StandardFonts, rgb } = window.PDFLib;
    const pdfDoc = await PDFDocument.create();
    const helv = await pdfDoc.embedFont(StandardFonts.Helvetica);

    for (let idx = 0; idx < snapshots.length; idx++) {
      const snap = snapshots[idx];
      if (!snap?.dataUrl) continue;
      const jpgPrep = await preprocessCanvas(snap.dataUrl, {
        boostInk: false,
        upscale2x: false,
        maxSide: 1600,
        outputMime: "image/jpeg",
        quality: 0.86,
        returnMeta: true,
      });
      const jpgBytes = dataUrlToUint8Array(jpgPrep.dataUrl);
      const jpgImg = await pdfDoc.embedJpg(jpgBytes);
      const pageW = 595;
      const pageH = Math.max(200, Math.round(pageW * (jpgImg.height / Math.max(1, jpgImg.width))));
      const page = pdfDoc.addPage([pageW, pageH]);

      // Draw scanned image visually, then place invisible selectable/searchable text layer at scaled coordinates
      page.drawImage(jpgImg, { x: 0, y: 0, width: pageW, height: pageH });

      const words = Array.isArray(snap.words) ? snap.words : [];
      if (words.length > 0 && snap.ocrWidth > 0 && snap.ocrHeight > 0) {
        const sx = pageW / snap.ocrWidth;
        const sy = pageH / snap.ocrHeight;
        for (const w of words) {
          const safe = toWinAnsiSafe(w.text);
          if (!safe) continue;
          const b = w.bbox;
          const boxH = Math.max(6, (b.y1 - b.y0) * sy);
          const fontSize = Math.max(6, Math.min(42, boxH * 0.85));
          const pdfX = Math.max(0, Math.min(pageW - 4, b.x0 * sx));
          const pdfY = Math.max(2, Math.min(pageH - fontSize, pageH - b.y1 * sy));
          try {
            page.drawText(safe, {
              x: pdfX,
              y: pdfY,
              size: fontSize,
              font: helv,
              color: rgb(0, 0, 0),
              opacity: 0,
            });
          } catch {}
        }
      } else {
        const pageText = String(snap.ocrText || (snapshots.length === 1 ? elOutput.value : "") || "");
        const lines = pageText.split(/\r?\n/).map(toWinAnsiSafe).filter(Boolean);
        if (lines.length > 0) {
          const margin = 24;
          const usableH = Math.max(40, pageH - margin * 2);
          const stepY = usableH / lines.length;
          const fontSize = Math.max(7, Math.min(12, stepY * 0.72));
          for (let li = 0; li < lines.length; li++) {
            const pdfY = Math.max(margin, pageH - margin - (li + 1) * stepY);
            try {
              page.drawText(lines[li].slice(0, 140), {
                x: margin,
                y: pdfY,
                size: fontSize,
                font: helv,
                color: rgb(0, 0, 0),
                opacity: 0,
              });
            } catch {}
          }
        }
      }
    }
    return await pdfDoc.save();
  }

  if (elBtnDownloadPdf) {
    elBtnDownloadPdf.addEventListener("click", async () => {
      if (!state.lastSnapshots || state.lastSnapshots.length === 0) {
        showFriendlyAlert("Run extraction on images or PDF pages first, then click Save Searchable .pdf.", "warn");
        return;
      }
      const origLabel = elBtnDownloadPdf.textContent;
      elBtnDownloadPdf.disabled = true;
      elBtnDownloadPdf.textContent = "Building PDF...";
      try {
        const bytes = await buildSearchablePdfBytes(state.lastSnapshots);
        const blob = new Blob([bytes], { type: "application/pdf" });
        const url = URL.createObjectURL(blob);
        const a = document.createElement("a");
        a.href = url;
        a.download = `mlpocr-searchable-${new Date().toISOString().slice(0, 10)}.pdf`;
        document.body.appendChild(a);
        a.click();
        a.remove();
        URL.revokeObjectURL(url);
      } catch (err) {
        showFriendlyAlert(err?.message || "Could not create Searchable PDF right now.", "error");
      } finally {
        elBtnDownloadPdf.disabled = false;
        elBtnDownloadPdf.textContent = origLabel;
      }
    });
  }

  if (elBtnDownloadMd) {
    elBtnDownloadMd.addEventListener("click", () => {
      const md = formatMarkdownNote(elOutput.value || "");
      if (!md) return;
      const blob = new Blob([md], { type: "text/markdown;charset=utf-8" });
      const url = URL.createObjectURL(blob);
      const a = document.createElement("a");
      a.href = url;
      a.download = `mlpocr-note-${new Date().toISOString().slice(0, 10)}.md`;
      document.body.appendChild(a);
      a.click();
      a.remove();
      URL.revokeObjectURL(url);
    });
  }

  elBtnDownloadTxt.addEventListener("click", () => {
    const content = elOutput.value || "";
    if (!content.trim()) return;
    const blob = new Blob([content], { type: "text/plain;charset=utf-8" });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = `mlpocr-extracted-${new Date().toISOString().slice(0, 10)}.txt`;
    document.body.appendChild(a);
    a.click();
    a.remove();
    URL.revokeObjectURL(url);
  });

  if (elBtnTranslateOut) {
    elBtnTranslateOut.addEventListener("click", async () => {
      const txt = (elOutput.value || "").trim();
      if (!txt) return;
      const target = getSelectedTranslateTo();
      if (!target || target === "Off") {
        showFriendlyAlert("Pick a target language in the Translate dropdown first (e.g. English, Hindi, Tamil).", "warn");
        return;
      }
      const origTxt = elBtnTranslateOut.textContent;
      elBtnTranslateOut.disabled = true;
      elBtnTranslateOut.textContent = "Translating...";
      try {
        const acctUser = window.MlpAuth?.getState?.()?.user;
        if (tabScopedGeminiKey) {
          const model = (tabCachedModels[0] || "gemini-flash-lite-latest");
          const resp = await fetch(
            `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent?key=${encodeURIComponent(tabScopedGeminiKey)}`,
            {
              method: "POST",
              headers: { "Content-Type": "application/json" },
              body: JSON.stringify({
                contents: [{ parts: [{ text: `Translate the following text into ${target}, keeping formatting, lists, tables, and equations intact:\n\n${txt}` }] }],
                generationConfig: { temperature: 0.1, maxOutputTokens: 8192 },
              }),
            }
          );
          if (!resp.ok) throw new Error(`Translation failed (${resp.status}).`);
          const j = await resp.json();
          const out = extractGeminiTextLocal(j);
          if (out) { elOutput.value = out; updateOutputStats(); }
        } else {
          const resp = await fetch("/api/ocr", {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify({
              mode: "translate",
              textToTranslate: txt,
              translateTo: target,
              useSavedAccountKey: Boolean(acctUser?.hasSavedKey),
            }),
          });
          const data = await resp.json().catch(() => ({}));
          if (!resp.ok) throw new Error(data.error || `Translation failed (${resp.status}).`);
          if (data.text) { elOutput.value = String(data.text).trim(); updateOutputStats(); }
        }
      } catch (err) {
        showFriendlyAlert(err?.message || "Could not translate extracted text.", "error");
      } finally {
        elBtnTranslateOut.disabled = false;
        elBtnTranslateOut.textContent = origTxt;
      }
    });
  }

  // Receive clipped captures from MLPocr Web Clipper (Chrome/Edge Extension)
  window.addEventListener("message", (ev) => {
    if (ev.origin !== window.location.origin) return;
    if (!ev.data || ev.data.type !== "MLPOCR_CLIP_IMAGE" || !ev.data.clip?.dataUrl) return;
    const clip = ev.data.clip;
    if (state.queue.length >= 50) return;
    const img = new Image();
    img.onload = () => {
      state.queue.push({
        id: clip.id || `clip-${Date.now()}`,
        name: clip.name || `web-clip-${state.queue.length + 1}.png`,
        dataUrl: clip.dataUrl,
        width: img.naturalWidth,
        height: img.naturalHeight,
      });
      if (clip.format) setOutputFormat(clip.format);
      if (clip.translateTo && elSelTranslateTo) elSelTranslateTo.value = clip.translateTo;
      updateQueueUi();
      showFriendlyAlert(`Received "${clip.name || "Web Clip"}" from MLPocr Web Clipper! Click Extract & Copy Text.`, "info");
    };
    img.src = clip.dataUrl;
  });

  window.addEventListener("mlp:auth-changed", (e) => {
    const user = e.detail?.user;
    if (!user) {
      tabScopedGeminiKey = "";
      tabCachedModels = [];
      if (elByokBar) elByokBar.style.display = "none";
      if (elToggleByok) elToggleByok.textContent = "Use your own Gemini key";
    } else if (user.prefs && !state.isProcessing && state.queue.length === 0) {
      if (user.prefs.outputFormat && user.prefs.outputFormat !== state.outputFormat) {
        state.outputFormat = user.prefs.outputFormat;
        elFormatBtns.forEach((b) =>
          b.classList.toggle("selected", b.getAttribute("data-format") === state.outputFormat)
        );
      }
      if (elChkBoostInk && typeof user.prefs.boostInk === "boolean") elChkBoostInk.checked = user.prefs.boostInk;
      if (elChkUpscale && typeof user.prefs.upscale === "boolean") elChkUpscale.checked = user.prefs.upscale;
      if (elChkPageLabels && typeof user.prefs.pageLabels === "boolean") elChkPageLabels.checked = user.prefs.pageLabels;
    }
    updateQuotaUi();
  });

  const defaultEngine = document.getElementById("workbench")?.getAttribute("data-default-engine");
  if (defaultEngine === "vision") {
    setEngine("vision");
  }
  updateQueueUi();
  refreshHealth();
})();
