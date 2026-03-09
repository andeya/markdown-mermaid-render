# markdown-mermaid-render

A [Cursor Skill](https://docs.cursor.com/context/skills) that batch-renders Mermaid code blocks from Markdown files to **SVG + PNG** using the [MermaidChart](https://www.mermaidchart.com/) theme — pixel-accurate to the Cursor / VS Code extension preview.

## Features

- **Dual output** — SVG (vector, sanitized for broad compatibility) + PNG (8x high-DPI raster, full visual fidelity)
- **Auto-discovery** — finds the MermaidChart extension and Puppeteer dynamically; no hardcoded paths, survives version upgrades
- **MermaidChart theme** — uses the extension's bundled Mermaid library with the native `mc` theme, including gradient borders and subgraph color cycling
- **SVG sanitization** — converts `foreignObject` to native `<text>`, strips CSS animations / filters, normalizes colors to hex
- **Configurable** — scale factor and theme via environment variables

## Prerequisites

| Dependency                                                                                                              | Install                           |
| ----------------------------------------------------------------------------------------------------------------------- | --------------------------------- |
| [MermaidChart VS Code extension](https://marketplace.visualstudio.com/items?itemName=MermaidChart.vscode-mermaid-chart) | Install in Cursor or VS Code      |
| [Puppeteer](https://pptr.dev/)                                                                                          | `npm i -g puppeteer`              |
| Node.js >= 18                                                                                                           | [nodejs.org](https://nodejs.org/) |

## Installation

### As a Cursor Skill (recommended)

Clone or copy into your personal skills directory:

```bash
# Personal (available across all projects)
git clone https://github.com/<your-org>/markdown-mermaid-render.git ~/.cursor/skills/markdown-mermaid-render

# Or project-level (shared via repo)
git clone https://github.com/<your-org>/markdown-mermaid-render.git .cursor/skills/markdown-mermaid-render
```

Once installed, Cursor will auto-discover the skill. You can also attach it manually via `@markdown-mermaid-render` in chat.

### Standalone (without Cursor)

```bash
git clone https://github.com/<your-org>/markdown-mermaid-render.git
bash markdown-mermaid-render/scripts/markdown-mermaid-render.sh path/to/document.md
```

## Usage

```bash
bash ~/.cursor/skills/markdown-mermaid-render/scripts/markdown-mermaid-render.sh <markdown-file>
```

Output is written to `{filename}-mermaid/` next to the source file:

```
document-mermaid/
├── Untitled-1.png    # 8x high-DPI PNG
├── Untitled-1.svg    # Sanitized standalone SVG
├── Untitled-2.png
├── Untitled-2.svg
└── ...
```

### Environment Variables

| Variable        | Default | Description                                  |
| --------------- | ------- | -------------------------------------------- |
| `MERMAID_SCALE` | `8`     | PNG device scale factor (`2`, `4`, `8`, ...) |
| `MERMAID_THEME` | `mc`    | Mermaid theme name                           |

```bash
MERMAID_SCALE=4 bash scripts/markdown-mermaid-render.sh doc.md
```

![ScreenShot.png](ScreenShot.png)

## How It Works

````
Markdown ──▶ Extract ```mermaid blocks ──▶ Puppeteer + MermaidChart bundle
                                               │
                                    ┌──────────┴──────────┐
                                    ▼                     ▼
                              DOM screenshot        SVG extraction
                              (full fidelity)       + sanitization
                                    │                     │
                                    ▼                     ▼
                                 .png                   .svg
````

1. **Extract** — parses the Markdown file for ` ```mermaid ` code blocks
2. **Render** — loads each block in headless Chromium using the MermaidChart extension's bundled `bundle.js`
3. **PNG** — takes an element screenshot from the fully rendered DOM (preserves gradients, shadows, animations)
4. **SVG** — extracts the SVG from the DOM and sanitizes it:
   - `foreignObject` → native `<text>` + `<tspan>`
   - Strips `<filter>`, `@keyframes`, `animation` CSS
   - Converts `hsl()` / `rgba()` → hex
   - Removes non-essential `data-*`, `role`, `aria-*` attributes
   - Sets explicit `width` / `height` from `viewBox`

## SVG Compatibility

The sanitized SVG is designed for maximum compatibility:

| Feature                        | Handled                            |
| ------------------------------ | ---------------------------------- |
| `foreignObject` (HTML-in-SVG)  | Converted to `<text>`              |
| CSS `filter: drop-shadow()`    | Stripped                           |
| CSS `@keyframes` / `animation` | Stripped                           |
| `hsl()` colors                 | Converted to hex                   |
| `rgba()` colors                | Converted to hex                   |
| `width="100%"`                 | Replaced with explicit pixel value |

For environments with limited SVG support (WPS, Office, etc.), use the `.png` files instead.

## License

MIT
