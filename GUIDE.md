# Step-by-Step User Guide — Multi-Page Screen & Image OCR

## Method A: Auto Multi-Page Capture (Browser Viewers / Slides)

1. Open your slides or online viewer in Brave, Chrome, or Edge.
2. Zoom out slightly (`Ctrl + -`) if needed so one full slide/page fits cleanly on screen.
3. Launch **Multi-Page Screen OCR** and click **Select Slide / PDF Area**.
4. Drag a rectangle strictly around the document content area (skip browser tabs/toolbars).
5. Configure capture controls:
   - **Pages:** Enter the number of pages (e.g., `5` or `10`), **or** check **Auto-detect total pages (capture until end, max 50)**.
   - **Next-Page Action:** Choose `Page Down ({PGDN})` for most document viewers, `Right Arrow ({RIGHT})` for slide decks, or `Mouse Wheel Scroll Down` for continuous scrolling pages.
   - **Wait (ms):** Default `1200` ms (increase to `2000` ms on slow connections).
6. Click **Start Auto-Capture + OCR (3s delay)** and switch to your browser window within 3 seconds.
7. Once complete, all pages (`===== Page 1 =====`, `===== Page 2 =====`, ...) are placed in the editor and **automatically copied to your Clipboard**.

---

## Method B: Manual Multi-Snap / Image Batch Queue

Use this when pages have irregular heights or you already have screenshots:

1. Use **+ Snap Area (3s delay)** repeatedly as you manually scroll to each section.
2. Or click **+ Paste Clipboard Image** / **+ Load Image Files...** to queue existing images.
3. Click **OCR Queue & Copy** to extract all queued items in order and copy the combined text to Clipboard.

---

## Tips for Best Accuracy

- **2-Column Documents:** Coordinate layout sorting keeps lines aligned left-to-right; for tight 2-column layouts, select only one column at a time or refer to the saved PNGs in `captures/`.
- **Watermarks:** Keep **Auto-remove repeated headers/watermarks across pages** checked to strip repeating page footers/addresses.
- **Diagrams & Complex Math:** Keep **Also save captured page PNGs** checked so visual diagrams and complex fractions are preserved as images in `captures/`.

---

## Method C: Extracting Tables to Excel / Google Sheets / CSV (`Table Mode`)

1. Queue your table image, PDF page, or screen capture (`+ Snap Area` / `Ctrl+V`).
2. Tick **`Table Mode (Excel/CSV)`** (automatically activates **AI Vision** so rows, merged headers, and empty cells stay aligned as Markdown `| Col 1 | Col 2 |` tables). *(Note: Even after running Offline Print OCR on clean space-aligned tables, `Copy Excel` / `Save .csv` will split aligned columns.)*
3. Click **`OCR Queue & Copy`**.
4. Choose your export format from the bottom output bar:
   - **`Copy Excel`:** Copies tab-separated columns (`TSV`) to your clipboard — click inside Excel or Google Sheets and press `Ctrl+V` to fill real spreadsheet cells automatically.
   - **`Save .csv...`:** Downloads a UTF-8 BOM `.csv` spreadsheet so Hindi, Tamil, currency (`₹`), and math symbols open cleanly in Microsoft Excel without garbled characters.
