#!/usr/bin/env bash
#
# markdown-mermaid-render.sh — Batch render Mermaid code blocks from a Markdown file
# to SVG + PNG using the MermaidChart theme via headless Chromium.
#
# Usage:  markdown-mermaid-render.sh <markdown-file>
# Env:    MERMAID_SCALE  — PNG device scale factor (default: 8)
#         MERMAID_THEME  — Mermaid theme name (default: mc)

set -euo pipefail

SCALE="${MERMAID_SCALE:-8}"
THEME="${MERMAID_THEME:-mc}"

# ── Argument check ──────────────────────────────────────────────────────────

if [[ $# -lt 1 || "$1" == "-h" || "$1" == "--help" ]]; then
  cat <<EOF
Usage: $(basename "$0") <markdown-file>

Extracts all \`\`\`mermaid code blocks from a Markdown file and renders each
as Untitled-{N}.svg + Untitled-{N}.png in a sibling {filename}-mermaid/ dir.

Environment variables:
  MERMAID_SCALE   PNG device scale factor (default: 8)
  MERMAID_THEME   Mermaid theme name       (default: mc)

Prerequisites:
  - MermaidChart VS Code extension (Cursor or VS Code)
  - Puppeteer installed globally (npm i -g puppeteer)
  - Node.js >= 18
EOF
  exit 0
fi

MD_FILE="$1"
if [[ ! -f "$MD_FILE" ]]; then
  echo "Error: file not found: $MD_FILE" >&2
  exit 1
fi

MD_DIR="$(cd "$(dirname "$MD_FILE")" && pwd)"
MD_BASE="$(basename "$MD_FILE" .md)"
OUT_DIR="$MD_DIR/${MD_BASE}-mermaid"
rm -rf "$OUT_DIR"
mkdir -p "$OUT_DIR"

# ── Dynamic discovery: MermaidChart extension ───────────────────────────────

EXTENSION_DIR=""
SEARCH_DIRS=(
  "$HOME/.cursor/extensions"
  "$HOME/.vscode/extensions"
  "$HOME/.vscode-server/extensions"
)
for candidate in "${SEARCH_DIRS[@]}"; do
  [[ -d "$candidate" ]] || continue
  found="$(ls -d "$candidate"/mermaidchart.vscode-mermaid-chart-* 2>/dev/null | sort -V | tail -1)"
  if [[ -n "$found" ]]; then
    EXTENSION_DIR="$found"
    break
  fi
done

if [[ -z "$EXTENSION_DIR" ]]; then
  echo "Error: MermaidChart extension not found." >&2
  echo "Searched: ${SEARCH_DIRS[*]}" >&2
  echo "Install: https://marketplace.visualstudio.com/items?itemName=MermaidChart.vscode-mermaid-chart" >&2
  exit 1
fi

MERMAID_BUNDLE="$EXTENSION_DIR/dist-preview/bundle.js"
if [[ ! -f "$MERMAID_BUNDLE" ]]; then
  echo "Error: bundle.js not found in $EXTENSION_DIR/dist-preview/" >&2
  exit 1
fi

# ── Dynamic discovery: Puppeteer ────────────────────────────────────────────

PUPPETEER_DIR=""
SEARCH_ROOTS=()
[[ -d "$HOME/Library/pnpm/global" ]]           && SEARCH_ROOTS+=("$HOME/Library/pnpm/global")
[[ -d "$HOME/.local/share/pnpm/global" ]]      && SEARCH_ROOTS+=("$HOME/.local/share/pnpm/global")
npm_root="$(npm root -g 2>/dev/null || true)"
[[ -n "$npm_root" && -d "$npm_root" ]]         && SEARCH_ROOTS+=("$npm_root")
pnpm_root="$(pnpm root -g 2>/dev/null || true)"
[[ -n "$pnpm_root" && -d "$pnpm_root" ]]       && SEARCH_ROOTS+=("$pnpm_root")

for search_root in "${SEARCH_ROOTS[@]}"; do
  pkg="$(find "$search_root" -path "*/puppeteer/package.json" -print -quit 2>/dev/null)"
  if [[ -n "$pkg" ]]; then
    PUPPETEER_DIR="$(dirname "$pkg")"
    break
  fi
done

if [[ -z "$PUPPETEER_DIR" || ! -d "$PUPPETEER_DIR" ]]; then
  echo "Error: Puppeteer not found globally." >&2
  echo "Install: npm i -g puppeteer" >&2
  exit 1
fi

# ── Extract mermaid code blocks ─────────────────────────────────────────────

TMPDIR_WORK="$(mktemp -d)"
trap 'rm -rf "$TMPDIR_WORK"' EXIT

cp "$MERMAID_BUNDLE" "$TMPDIR_WORK/bundle.js"

IDX=0
IN_BLOCK=false
BLOCK_CONTENT=""

while IFS= read -r line || [[ -n "$line" ]]; do
  if [[ "$IN_BLOCK" == false ]]; then
    if [[ "$line" =~ ^\`\`\`mermaid[[:space:]]*$ ]]; then
      IN_BLOCK=true
      BLOCK_CONTENT=""
    fi
  else
    if [[ "$line" =~ ^\`\`\`[[:space:]]*$ ]]; then
      IN_BLOCK=false
      IDX=$((IDX + 1))
      printf '%s\n' "$BLOCK_CONTENT" > "$TMPDIR_WORK/block-${IDX}.mmd"
    else
      if [[ -n "$BLOCK_CONTENT" ]]; then
        BLOCK_CONTENT="${BLOCK_CONTENT}
${line}"
      else
        BLOCK_CONTENT="$line"
      fi
    fi
  fi
done < "$MD_FILE"

if [[ "$IDX" -eq 0 ]]; then
  echo "No mermaid code blocks found in $MD_FILE"
  exit 0
fi

# ── Render via Puppeteer + MermaidChart bundle ──────────────────────────────

cat > "$TMPDIR_WORK/render.cjs" <<ENDSCRIPT
const { createRequire } = require('module');
const customRequire = createRequire('${PUPPETEER_DIR}/package.json');
const puppeteer = customRequire('puppeteer');
const fs = require('fs');
const path = require('path');

const tmpDir  = process.argv[2];
const outDir  = process.argv[3];
const count   = parseInt(process.argv[4]);
const scale   = parseInt(process.argv[5]) || 8;
const theme   = process.argv[6] || 'mc';

(async () => {
  const browser = await puppeteer.launch({
    headless: true,
    args: ['--no-sandbox', '--disable-setuid-sandbox', '--allow-file-access-from-files']
  });
  const page = await browser.newPage();
  await page.setViewport({ width: 4096, height: 4096, deviceScaleFactor: scale });

  for (let i = 1; i <= count; i++) {
    const mmdCode = fs.readFileSync(path.resolve(tmpDir, 'block-' + i + '.mmd'), 'utf8');
    const svgFile = path.resolve(outDir, 'Untitled-' + i + '.svg');
    const pngFile = path.resolve(outDir, 'Untitled-' + i + '.png');

    const escapedCode = mmdCode
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;');

    const htmlPath = path.resolve(tmpDir, 'page-' + i + '.html');
    fs.writeFileSync(htmlPath,
      '<!DOCTYPE html><html><head>' +
      '<style>body{margin:0;padding:0;background:white}.mermaid{display:inline-block}</style>' +
      '</head><body>' +
      '<div id="markdown-mermaid" data-light-mode-theme="' + theme + '"></div>' +
      '<div class="mermaid">' + escapedCode + '</div>' +
      '<script src="./bundle.js"><\/script>' +
      '</body></html>'
    );

    await page.goto('file://' + htmlPath, { waitUntil: 'load', timeout: 30000 });

    try {
      await page.waitForFunction(() => {
        const el = document.querySelector('.mermaid');
        return el && (el.querySelector('svg') !== null || el.querySelector('.mermaid-error') !== null);
      }, { timeout: 20000 });
    } catch (e) {
      console.error('Warning: Block ' + i + ' render timeout — skipped');
      continue;
    }

    // ── PNG: screenshot from original DOM (full theme fidelity) ──
    await new Promise(r => setTimeout(r, 300));
    const mermaidEl = await page.\$('.mermaid');
    if (mermaidEl) {
      await mermaidEl.screenshot({ path: pngFile, type: 'png', omitBackground: false });
    }

    // ── SVG: extract and sanitize for standalone use ──
    const svgContent = await page.evaluate(() => {
      const svg = document.querySelector('.mermaid svg');
      if (!svg) return null;

      const NS = 'http://www.w3.org/2000/svg';

      // Convert foreignObject → native SVG <text> + <tspan>
      svg.querySelectorAll('foreignObject').forEach(fo => {
        const w = parseFloat(fo.getAttribute('width')  || '0');
        const h = parseFloat(fo.getAttribute('height') || '0');
        const x = parseFloat(fo.getAttribute('x') || '0');
        const y = parseFloat(fo.getAttribute('y') || '0');

        const lines = [];
        const label = fo.querySelector('.nodeLabel, .edgeLabel, span');
        if (label) {
          label.innerHTML.split(/<br\s*\/?>|<\/p>\s*<p[^>]*>/i).forEach(part => {
            const tmp = document.createElement('div');
            tmp.innerHTML = part.replace(/<[^>]+>/g, '');
            const t = tmp.textContent.trim();
            if (t) lines.push(t);
          });
        }
        if (lines.length === 0) { fo.remove(); return; }

        const ref = fo.querySelector('span') || fo.querySelector('div');
        const cs  = ref ? window.getComputedStyle(ref) : null;
        const fontSize   = cs ? parseFloat(cs.fontSize) : 14;
        const fontFamily = cs ? cs.fontFamily : 'arial, sans-serif';
        const color      = cs ? cs.color : '#333';

        const textEl = document.createElementNS(NS, 'text');
        const cx = x + w / 2;
        const lh = fontSize * 1.5;
        const sy = y + (h - lines.length * lh) / 2 + fontSize;

        textEl.setAttribute('x', cx);
        textEl.setAttribute('y', sy);
        textEl.setAttribute('text-anchor', 'middle');
        textEl.setAttribute('font-family', fontFamily);
        textEl.setAttribute('font-size', fontSize);
        textEl.setAttribute('fill', color);

        lines.forEach((line, idx) => {
          const ts = document.createElementNS(NS, 'tspan');
          ts.setAttribute('x', cx);
          if (idx > 0) ts.setAttribute('dy', lh);
          ts.textContent = line;
          textEl.appendChild(ts);
        });
        fo.replaceWith(textEl);
      });

      // Strip SVG filter elements and inline filter styles
      svg.querySelectorAll('filter').forEach(f => f.remove());
      svg.querySelectorAll('[filter]').forEach(el => el.removeAttribute('filter'));
      svg.querySelectorAll('[style]').forEach(el => el.style.removeProperty('filter'));

      // Remove non-essential attributes (keep data-look for CSS styling)
      [svg, ...svg.querySelectorAll('*')].forEach(el => {
        [...el.attributes]
          .filter(a => (a.name.startsWith('data-') && a.name !== 'data-look')
                    || a.name === 'role' || a.name.startsWith('aria-'))
          .forEach(a => el.removeAttribute(a.name));
      });

      // Set explicit dimensions from viewBox
      const vb = svg.getAttribute('viewBox');
      if (vb) {
        const [,,vw,vh] = vb.split(/\s+/);
        svg.setAttribute('width', vw);
        svg.setAttribute('height', vh);
      }
      svg.style.removeProperty('max-width');

      if (!svg.getAttribute('xmlns'))       svg.setAttribute('xmlns', NS);
      if (!svg.getAttribute('xmlns:xlink')) svg.setAttribute('xmlns:xlink', 'http://www.w3.org/1999/xlink');

      return svg.outerHTML;
    });

    if (!svgContent) {
      console.error('Warning: Block ' + i + ' SVG extraction failed — skipped');
      continue;
    }

    // ── CSS post-processing for cross-renderer compatibility ──
    let out = svgContent;
    out = out.replace(/@keyframes\s+[\w-]+\s*\{[^}]*\{[^}]*\}[^}]*\}/g, '');
    out = out.replace(/animation:[^;]+;/g, '');
    out = out.replace(/filter:[^;}"]+;?/g, '');
    out = out.replace(/hsl\(\s*(\d+)\s*,\s*(\d+)%\s*,\s*(\d+)%\s*\)/g, (_, h, s, l) => {
      h = parseInt(h)/360; s = parseInt(s)/100; l = parseInt(l)/100;
      let r, g, b;
      if (s === 0) { r = g = b = l; } else {
        const q = l<0.5 ? l*(1+s) : l+s-l*s, p = 2*l-q;
        const f = (p,q,t) => { t=((t%1)+1)%1; return t<1/6?p+(q-p)*6*t:t<1/2?q:t<2/3?p+(q-p)*(2/3-t)*6:p; };
        r = f(p,q,h+1/3); g = f(p,q,h); b = f(p,q,h-1/3);
      }
      const x = c => Math.round(c*255).toString(16).padStart(2,'0');
      return '#'+x(r)+x(g)+x(b);
    });
    out = out.replace(/rgba\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*,\s*[\d.]+\s*\)/g,
      (_, r, g, b) => '#'+[r,g,b].map(c=>parseInt(c).toString(16).padStart(2,'0')).join(''));
    out = out.replace(/<style>\s*<\/style>/g, '');
    out = '<?xml version="1.0" encoding="UTF-8"?>\n' + out;

    fs.writeFileSync(svgFile, out, 'utf8');
    console.log('  [' + i + '/' + count + '] Untitled-' + i + '.svg + .png');
  }

  await browser.close();
  console.log('Done — ' + count + ' diagram(s) written to ' + outDir + '/');
})();
ENDSCRIPT

echo "Rendering $IDX mermaid block(s) (theme=$THEME, scale=${SCALE}x) ..."
node "$TMPDIR_WORK/render.cjs" "$TMPDIR_WORK" "$OUT_DIR" "$IDX" "$SCALE" "$THEME"
