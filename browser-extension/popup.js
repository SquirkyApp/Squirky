/* No remote requests, debugger access, or persistent website access. */
const MAX_PIXELS = 64000000;
const MAX_SIDE = 30000;
const MAX_TILES = 80;
const pause = ms => new Promise(resolve => setTimeout(resolve, ms));
const status = document.getElementById('status');
const button = document.getElementById('capture');
let running = false;
let targetTab;

async function execute(func, args = []) {
  const results = await chrome.scripting.executeScript({target: {tabId: targetTab.id}, func, args});
  if (!results[0]) throw new Error('The page is no longer available.');
  return results[0].result;
}

async function restore() {
  if (!targetTab) return;
  try {
    await execute(() => {
      const state = globalThis.__squirkyFullPage;
      if (!state) return;
      for (const [element, visibility] of state.hidden) element.style.visibility = visibility;
      clearTimeout(state.watchdog);
      document.documentElement.style.scrollBehavior = state.behavior;
      document.documentElement.style.scrollSnapType = state.snap;
      window.scrollTo(state.x, state.y);
      delete globalThis.__squirkyFullPage;
    });
  } catch (_) { /* Navigated/closed tab cannot be restored. */ }
}

// A closed popup cancels the operation. Restore the page without capturing more.
window.addEventListener('pagehide', () => { void restore(); });

button.addEventListener('click', async () => {
  if (running) return;
  running = true; button.disabled = true;
  try {
    [targetTab] = await chrome.tabs.query({active: true, currentWindow: true});
    if (!targetTab?.id || !/^https?:\/\//.test(targetTab.url || '')) {
      throw new Error('Open a normal HTTP or HTTPS page. Browser settings, PDFs, and extension pages are not supported.');
    }
    const initialURL = targetTab.url;
    const page = await execute(() => {
      if (globalThis.__squirkyFullPage) throw new Error('A capture is already in progress.');
      const root = document.documentElement;
      globalThis.__squirkyFullPage = {x: scrollX, y: scrollY, behavior: root.style.scrollBehavior,
        snap: root.style.scrollSnapType, hidden: []};
      // Popup teardown is not guaranteed to finish an async restore. A page-side
      // watchdog repairs scrolling and fixed elements if that happens.
      globalThis.__squirkyFullPage.watchdog = setTimeout(() => {
        const state = globalThis.__squirkyFullPage;
        if (!state) return;
        for (const [element, visibility] of state.hidden) element.style.visibility = visibility;
        root.style.scrollBehavior = state.behavior; root.style.scrollSnapType = state.snap;
        window.scrollTo(state.x, state.y); delete globalThis.__squirkyFullPage;
      }, 90000);
      root.style.scrollBehavior = 'auto'; root.style.scrollSnapType = 'none';
      return {width: Math.max(root.scrollWidth, root.clientWidth), height: Math.max(root.scrollHeight, root.clientHeight),
        viewportWidth: innerWidth, viewportHeight: innerHeight, scale: devicePixelRatio};
    });
    const width = Math.ceil(page.width * page.scale), height = Math.ceil(page.height * page.scale);
    const columns = Math.ceil(page.width / page.viewportWidth), rows = Math.ceil(page.height / page.viewportHeight);
    if (width > MAX_SIDE || height > MAX_SIDE || width * height > MAX_PIXELS || rows * columns > MAX_TILES) {
      throw new Error('This page exceeds the capture limit (64 million pixels, 30,000 pixels per side, or 80 tiles). Capture a region instead.');
    }
    const canvas = document.createElement('canvas'); canvas.width = width; canvas.height = height;
    const context = canvas.getContext('2d');
    if (!context) throw new Error('Could not create the page image.');
    let tiles = 0;
    for (let row = 0; row < rows; row++) {
      for (let col = 0; col < columns; col++) {
        const current = await chrome.tabs.get(targetTab.id);
        if (!current.active || current.url !== initialURL) throw new Error('Capture cancelled because the tab changed.');
        const position = await execute((x, y, hideFixed) => {
          if (hideFixed) {
            const state = globalThis.__squirkyFullPage;
            for (const element of document.querySelectorAll('body *')) {
              const position = getComputedStyle(element).position;
              if ((position === 'fixed' || position === 'sticky') && !state.hidden.some(item => item[0] === element)) {
                state.hidden.push([element, element.style.visibility]); element.style.visibility = 'hidden';
              }
            }
          }
          window.scrollTo(x, y);
          return {x: scrollX, y: scrollY, viewportWidth: innerWidth, viewportHeight: innerHeight, scale: devicePixelRatio};
        }, [col * page.viewportWidth, row * page.viewportHeight, tiles > 0]);
        // Chrome permits at most two captures per second; settle after scrolling.
        await pause(600);
        if (position.viewportWidth !== page.viewportWidth || position.viewportHeight !== page.viewportHeight || position.scale !== page.scale) {
          throw new Error('Capture cancelled because the browser size or zoom changed.');
        }
        const active = await chrome.tabs.query({active: true, windowId: targetTab.windowId});
        if (active[0]?.id !== targetTab.id) throw new Error('Capture cancelled because the active tab changed.');
        const uri = await chrome.tabs.captureVisibleTab(targetTab.windowId, {format: 'png'});
        const image = new Image(); image.src = uri; await image.decode();
        const sx = image.width / page.viewportWidth, sy = image.height / page.viewportHeight;
        // Clip overlapping final tiles so repeated fixed headers never overwrite earlier pixels.
        const targetX = col * page.viewportWidth, targetY = row * page.viewportHeight;
        const sourceX = Math.max(0, targetX - position.x), sourceY = Math.max(0, targetY - position.y);
        const cssWidth = Math.min(page.viewportWidth, page.width - targetX);
        const cssHeight = Math.min(page.viewportHeight, page.height - targetY);
        context.drawImage(image, sourceX * sx, sourceY * sy, cssWidth * sx, cssHeight * sy,
          Math.round(targetX * page.scale), Math.round(targetY * page.scale),
          Math.round(cssWidth * page.scale), Math.round(cssHeight * page.scale));
        status.textContent = `Capturing ${++tiles} of ${rows * columns}…`;
      }
    }
    await restore();
    status.textContent = 'Opening in Squirky…';
    const data = canvas.toDataURL('image/png').split(',')[1];
    if (!data || data.length > 55000000) throw new Error('The resulting PNG is too large. Capture a smaller region.');
    const result = await chrome.runtime.sendNativeMessage('org.squirky.app.capture', {version: 1, png: data});
    if (!result?.ok) throw new Error(result?.error || 'Squirky did not accept the image.');
    status.textContent = 'Opened in Squirky. The original is ready to paste; use Copy PNG after annotating.';
  } catch (error) {
    status.textContent = `${error.message}\nIf the native host was not found, install the Squirky browser capture host using its setup script.`;
  } finally {
    await restore(); running = false; button.disabled = false;
  }
});
