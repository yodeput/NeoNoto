(() => {
  const FALLBACK_RELEASE = {
    version: '1.0.0',
    tag: 'v1.0.0',
    publishedAt: '2026-12-13T04:44:37Z',
    releaseUrl: 'https://github.com/yodeput/NeoNoto/releases/tag/v1.0.0',
    notesUrl: './releases/v1.0.0.html',
    assets: {
      universal: {
        label: 'Universal',
        file: 'NeoNoto-1.0.0-universal.dmg',
        url: 'https://github.com/yodeput/NeoNoto/releases/download/v1.0.0/NeoNoto-1.0.0-universal.dmg',
        size: 12450234
      },
      arm64: {
        label: 'Apple Silicon',
        file: 'NeoNoto-1.0.0-arm64.dmg',
        url: 'https://github.com/yodeput/NeoNoto/releases/download/v1.0.0/NeoNoto-1.0.0-arm64.dmg',
        size: 10755419
      },
      intel: {
        label: 'Intel',
        file: 'NeoNoto-1.0.0-intel.dmg',
        url: 'https://github.com/yodeput/NeoNoto/releases/download/v1.0.0/NeoNoto-1.0.0-intel.dmg',
        size: 10841700
      }
    }
  };

  let releaseData = FALLBACK_RELEASE;
  let detected = { isMac: true, arch: 'universal', reason: 'Universal macOS build' };
  let activeArch = 'universal';

  function formatMB(bytes) {
    return `${(bytes / 1_000_000).toFixed(1)} MB`;
  }

  function detectWebGLRenderer() {
    try {
      const canvas = document.createElement('canvas');
      const gl = canvas.getContext('webgl') || canvas.getContext('experimental-webgl');
      if (!gl) return '';
      const ext = gl.getExtension('WEBGL_debug_renderer_info');
      const raw = ext ? gl.getParameter(ext.UNMASKED_RENDERER_WEBGL) : gl.getParameter(gl.RENDERER);
      return String(raw || '');
    } catch {
      return '';
    }
  }

  async function detectSystem() {
    const ua = navigator.userAgent || '';
    const platform = (navigator.userAgentData && navigator.userAgentData.platform) || navigator.platform || '';
    const isIOS = /iPhone|iPad|iPod/i.test(ua) || (/Mac/i.test(platform) && navigator.maxTouchPoints > 1);
    const isMac = !isIOS && (/Mac/i.test(platform) || /Macintosh|Mac OS X/i.test(ua));

    if (!isMac) {
      let osName = 'non-macOS';
      if (isIOS) osName = 'iOS / iPadOS';
      else if (/Win/i.test(platform) || /Windows/i.test(ua)) osName = 'Windows';
      else if (/Android/i.test(ua)) osName = 'Android';
      else if (/Linux/i.test(platform) || /Linux/i.test(ua)) osName = 'Linux';
      return { isMac: false, arch: 'universal', osName, badge: `${osName} detected · macOS 12+ required` };
    }

    if (navigator.userAgentData && typeof navigator.userAgentData.getHighEntropyValues === 'function') {
      try {
        const info = await navigator.userAgentData.getHighEntropyValues(['architecture']);
        const arch = String(info.architecture || '').toLowerCase();
        if (arch.includes('arm')) {
          return { isMac: true, arch: 'arm64', osName: 'macOS', badge: 'Detected Apple Silicon Mac' };
        }
        if (arch.includes('x86')) {
          return { isMac: true, arch: 'intel', osName: 'macOS', badge: 'Detected Intel Mac' };
        }
      } catch {
        // Fall through to GPU probe.
      }
    }

    const renderer = detectWebGLRenderer();
    if (/Apple\s*(M\d|GPU)/i.test(renderer)) {
      return { isMac: true, arch: 'arm64', osName: 'macOS', badge: 'Detected Apple Silicon Mac' };
    }
    if (/Intel|AMD|Radeon|NVIDIA/i.test(renderer)) {
      return { isMac: true, arch: 'intel', osName: 'macOS', badge: 'Detected Intel Mac' };
    }
    return { isMac: true, arch: 'universal', osName: 'macOS', badge: 'Detected macOS · Universal build' };
  }

  function applyDownloadBindings() {
    const asset = releaseData.assets[activeArch] || releaseData.assets.universal;
    const autoAsset = releaseData.assets[detected.arch] || releaseData.assets.universal;
    const ver = releaseData.version;

    document.querySelectorAll('[data-version]').forEach(el => {
      el.textContent = ver;
    });

    document.querySelectorAll('[data-release-link]').forEach(el => {
      el.setAttribute('href', releaseData.releaseUrl);
    });

    document.querySelectorAll('[data-notes-link]').forEach(el => {
      el.setAttribute('href', releaseData.notesUrl);
    });

    // Primary auto-detected download buttons (Nav & Hero)
    document.querySelectorAll('[data-download-auto]').forEach(el => {
      el.setAttribute('href', autoAsset.url);
      const kind = el.getAttribute('data-download-auto');
      if (kind === 'nav') {
        el.textContent = detected.arch === 'arm64' ? 'Download (Apple Silicon)' : detected.arch === 'intel' ? 'Download (Intel)' : 'Download';
      } else if (kind === 'hero') {
        if (detected.arch === 'arm64') el.textContent = `Download for Apple Silicon · v${ver}`;
        else if (detected.arch === 'intel') el.textContent = `Download for Intel Mac · v${ver}`;
        else el.textContent = `Download for macOS · v${ver}`;
      }
    });

    // Detected system badge
    document.querySelectorAll('[data-detect-badge]').forEach(el => {
      el.textContent = detected.badge;
    });

    // Segmented-picker controlled download button
    const pickerBtn = document.getElementById('dl-primary');
    if (pickerBtn) {
      pickerBtn.setAttribute('href', asset.url);
      pickerBtn.textContent = `Download ${asset.label} DMG · ${formatMB(asset.size)}`;
    }

    document.querySelectorAll('[data-arch-btn]').forEach(btn => {
      const isSelected = btn.getAttribute('data-arch-btn') === activeArch;
      btn.classList.toggle('active', isSelected);
      btn.setAttribute('aria-selected', String(isSelected));
    });

    // Direct DMG tiles on install.html
    document.querySelectorAll('[data-dmg-tile]').forEach(tile => {
      const key = tile.getAttribute('data-dmg-tile');
      const item = releaseData.assets[key];
      if (!item) return;
      tile.setAttribute('href', item.url);
      tile.classList.toggle('recommended', key === detected.arch);
      const sizeEl = tile.querySelector('[data-dmg-meta]');
      if (sizeEl) sizeEl.textContent = `${item.file} · ${formatMB(item.size)}`;
      const tagEl = tile.querySelector('[data-dmg-rec]');
      if (tagEl) tagEl.style.display = key === detected.arch ? 'inline-flex' : 'none';
    });
  }

  window.selectArch = function selectArch(arch) {
    if (!releaseData.assets[arch]) return;
    activeArch = arch;
    applyDownloadBindings();
  };

  window.copyCmd = function copyCmd(text, btn) {
    const finish = () => {
      const prev = btn.textContent;
      btn.textContent = 'Copied';
      setTimeout(() => { btn.textContent = prev; }, 1400);
    };
    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(text).then(finish).catch(() => fallbackCopy(text, finish));
    } else {
      fallbackCopy(text, finish);
    }
  };

  function fallbackCopy(text, done) {
    const ta = document.createElement('textarea');
    ta.value = text;
    ta.style.position = 'fixed';
    ta.style.opacity = '0';
    document.body.appendChild(ta);
    ta.select();
    try { document.execCommand('copy'); } catch {}
    document.body.removeChild(ta);
    done();
  }

  // Interactive NeoNoto Window Preview (only runs when present on index.html)
  const DOCS = {
    swift: {
      name: 'DocumentSession.swift',
      meta: 'NeoNoto/Documents',
      badgeClass: 'fi fi-swift',
      badgeText: 'Sw',
      cur: 7,
      hud: ['312 Chars · 44 Words · 12 Lines', 'Ln 8, Col 25', 'Swift', 'Tabs: 4', 'UTF-8'],
      outline: [['DocumentSession', 'L3'], ['activate(_:)', 'L7'], ['scheduleRecovery()', 'L10']],
      lines: [
        '<span class="cm">// Independent undo, selection &amp; scroll per document</span>',
        '<span class="kw">@MainActor</span>',
        '<span class="kw">final class</span> <span class="ty">DocumentSession</span>: <span class="ty">NSObject</span> {',
        '  <span class="kw">private(set) var</span> documents: [<span class="ty">Document</span>] = []',
        '  <span class="kw">private(set) var</span> activeDocument: <span class="ty">Document</span>?',
        '',
        '  <span class="kw">func</span> <span class="fn">activate</span>(_ doc: <span class="ty">Document</span>) {',
        '    activeDocument = <span class="sel">doc</span><span class="caret"></span>',
        '    windowController.<span class="fn">showEditor</span>(doc.<span class="fn">prepareEditor</span>())',
        '    <span class="fn">scheduleRecovery</span>(after: <span class="nu">0.35</span>)',
        '  }',
        '}'
      ],
      mm: [
        [['var(--tk-cm)', 82]],
        [['var(--tk-kw)', 38]],
        [['var(--tk-kw)', 30], ['var(--tk-ty)', 42]],
        [['var(--tk-kw)', 36], ['var(--tk-ty)', 34]],
        [['var(--tk-kw)', 36], ['var(--tk-ty)', 30]],
        [],
        [['var(--tk-kw)', 20], ['var(--tk-fn)', 34], ['var(--tk-ty)', 26]],
        [['var(--ed-fg)', 48], ['var(--tk-fn)', 24]],
        [['var(--ed-fg)', 34], ['var(--tk-fn)', 44]],
        [['var(--tk-fn)', 42], ['var(--tk-num)', 18]],
        [['var(--ed-fg)', 12]],
        [['var(--ed-fg)', 8]]
      ]
    },
    draft: {
      name: 'Release Checklist',
      meta: 'Unsaved Draft · Auto-saved',
      badgeClass: 'fi fi-draft',
      badgeText: 'T',
      cur: 3,
      hud: ['248 Chars · 39 Words · 9 Lines', 'Ln 4, Col 34', 'Markdown', 'Spaces: 2', 'UTF-8'],
      outline: [['# NeoNoto 1.0.0', 'L1'], ['## Shipped', 'L3']],
      lines: [
        '<span class="kw"># NeoNoto 1.0.0</span>',
        '',
        '<span class="ty">## Shipped</span>',
        '- <span class="fn">Liquid Glass</span> workspace &amp; auto-tabbed card<span class="caret"></span>',
        '- <span class="fn">34 languages</span> with async syntax coloring',
        '- <span class="fn">Dockable minimap</span>, outline &amp; floating HUD',
        '- <span class="fn">Sparkle 2</span> EdDSA-signed updates via Pages',
        '',
        '<span class="cm">Drafts persist safely until you save or discard.</span>'
      ],
      mm: [
        [['var(--tk-kw)', 56]],
        [],
        [['var(--tk-ty)', 44]],
        [['var(--tk-fn)', 40], ['var(--ed-fg)', 44]],
        [['var(--tk-fn)', 38], ['var(--ed-fg)', 42]],
        [['var(--tk-fn)', 42], ['var(--ed-fg)', 38]],
        [['var(--tk-fn)', 34], ['var(--ed-fg)', 46]],
        [],
        [['var(--tk-cm)', 78]]
      ]
    },
    md: {
      name: 'README.md',
      meta: 'NeoNoto',
      badgeClass: 'fi fi-md',
      badgeText: 'M↓',
      cur: 4,
      hud: ['214 Chars · 31 Words · 9 Lines', 'Ln 5, Col 41', 'Markdown', 'Tabs: 4', 'UTF-8'],
      outline: [['## Install', 'L1'], ['## Gatekeeper', 'L7']],
      lines: [
        '<span class="kw">## Install</span>',
        '',
        '<span class="cm">Universal build for Apple Silicon and Intel:</span>',
        '<span class="st">```sh</span>',
        '<span class="fn">brew install</span> --cask yodeput/tap/neonoto<span class="caret"></span>',
        '<span class="st">```</span>',
        '<span class="kw">## Gatekeeper</span>',
        '<span class="fn">xattr</span> -dr com.apple.quarantine /Applications/NeoNoto.app',
        '<span class="cm">Or allow once in Privacy &amp; Security.</span>'
      ],
      mm: [
        [['var(--tk-kw)', 42]],
        [],
        [['var(--tk-cm)', 76]],
        [['var(--tk-st)', 22]],
        [['var(--tk-fn)', 36], ['var(--ed-fg)', 48]],
        [['var(--tk-st)', 18]],
        [['var(--tk-kw)', 48]],
        [['var(--tk-fn)', 24], ['var(--ed-fg)', 64]],
        [['var(--tk-cm)', 62]]
      ]
    },
    json: {
      name: 'FileIconMappings.json',
      meta: 'NeoNoto/Resources',
      badgeClass: 'fi fi-json',
      badgeText: '{}',
      cur: 4,
      hud: ['188 Chars · 22 Words · 9 Lines', 'Ln 5, Col 24', 'JSON', 'Spaces: 2', 'UTF-8'],
      outline: [['extensions', 'L2'], ['light', 'L7']],
      lines: [
        '{',
        '  <span class="ty">"extensions"</span>: {',
        '    <span class="st">"swift"</span>: <span class="fn">"swift"</span>,',
        '    <span class="st">"md"</span>: <span class="fn">"markdown"</span>,',
        '    <span class="st">"ts"</span>: <span class="fn">"typescript"</span><span class="caret"></span>',
        '  },',
        '  <span class="ty">"light"</span>: { <span class="st">"json"</span>: <span class="fn">"json_light"</span> },',
        '  <span class="ty">"count"</span>: <span class="nu">34</span>',
        '}'
      ],
      mm: [
        [['var(--ed-fg)', 10]],
        [['var(--tk-ty)', 48]],
        [['var(--tk-st)', 28], ['var(--tk-fn)', 28]],
        [['var(--tk-st)', 22], ['var(--tk-fn)', 36]],
        [['var(--tk-st)', 22], ['var(--tk-fn)', 42]],
        [['var(--ed-fg)', 16]],
        [['var(--tk-ty)', 28], ['var(--tk-st)', 22], ['var(--tk-fn)', 30]],
        [['var(--tk-ty)', 32], ['var(--tk-num)', 16]],
        [['var(--ed-fg)', 10]]
      ]
    }
  };

  window.selectDoc = function selectDoc(key) {
    const d = DOCS[key];
    const codeEl = document.getElementById('nn-code');
    if (!d || !codeEl) return;
    const badge = document.getElementById('doc-badge');
    badge.className = d.badgeClass;
    badge.textContent = d.badgeText;
    document.getElementById('doc-name').textContent = d.name;
    document.getElementById('doc-meta').textContent = d.meta;
    codeEl.innerHTML = d.lines.map((l, i) =>
      `<div class="ln-row${i === d.cur ? ' cur' : ''}"><span class="gutter">${i + 1}</span><span>${l}</span></div>`
    ).join('');
    document.getElementById('nn-minimap').innerHTML = '<div class="mm-viewport"></div>' + d.mm.map(row =>
      `<div class="mm-line">${row.map(([c, w]) => `<span class="mm-seg" style="background:${c};width:${w}%"></span>`).join('')}</div>`
    ).join('');
    document.getElementById('nn-hud').innerHTML = d.hud.map((part, i) =>
      `${i > 0 ? '<span class="hud-sep"></span>' : ''}<span class="hud-pill">${part}</span>`
    ).join('');
    document.getElementById('insp-list').innerHTML = d.outline.map(([label, ln]) =>
      `<div class="insp-item"><span>${label}</span><span class="insp-ln">${ln}</span></div>`
    ).join('');
    document.querySelectorAll('.sb-row, .nn-tab').forEach(el => el.classList.toggle('active', el.dataset.doc === key));
  };

  window.setAppTheme = function setAppTheme(theme, btn) {
    const win = document.getElementById('nn-window');
    const stage = document.getElementById('stage');
    if (!win || !stage) return;
    win.classList.remove('t-light', 't-solarized');
    stage.classList.toggle('is-light', theme === 'light');
    if (theme === 'light') win.classList.add('t-light');
    if (theme === 'solarized') win.classList.add('t-solarized');
    if (btn && btn.parentElement) {
      btn.parentElement.querySelectorAll('button').forEach(b => b.classList.toggle('active', b === btn));
    }
  };

  window.toggleLeft = function toggleLeft() {
    const split = document.getElementById('nn-split');
    if (!split) return;
    const collapsed = split.classList.toggle('left-collapsed');
    document.getElementById('btn-left').classList.toggle('active', !collapsed);
  };

  window.toggleRight = function toggleRight() {
    const split = document.getElementById('nn-split');
    if (!split) return;
    const open = split.classList.toggle('right-open');
    document.getElementById('btn-right').classList.toggle('active', open);
  };

  async function init() {
    if (document.getElementById('nn-code')) {
      window.selectDoc('swift');
      if (window.matchMedia && window.matchMedia('(prefers-color-scheme: light)').matches) {
        const lightBtn = document.querySelector('.theme-seg button[data-theme="light"]');
        window.setAppTheme('light', lightBtn);
      }
    }

    const [sys, latest] = await Promise.all([
      detectSystem(),
      fetch('./release.json', { cache: 'no-cache' }).then(r => r.ok ? r.json() : null).catch(() => null)
    ]);

    if (latest && latest.assets && latest.assets.universal) {
      releaseData = latest;
    }
    detected = sys;
    activeArch = sys.arch;
    applyDownloadBindings();
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', init);
  } else {
    init();
  }
})();
