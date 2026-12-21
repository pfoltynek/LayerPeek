// The page works without this script.

// Highlights the download card of the visitor's system.
{
  const agent = navigator.userAgent;
  const os = /Android|iPhone|iPad/.test(agent) ? null
    : /Windows/.test(agent) ? 'windows'
    : /Macintosh/.test(agent) ? 'mac'
    : /Linux/.test(agent) ? 'linux' : null;
  if (os) document.querySelector(`[data-os="${os}"]`)?.classList.add('mine');
}

// The links point to the release that was the latest when the website was built; a newer one replaces them here.
fetch('https://api.github.com/repos/pfoltynek/LayerPeek/releases/latest')
  .then(response => response.ok ? response.json() : Promise.reject(new Error(`GitHub API: ${response.status}`)))
  .then(({ assets }) => {
    for (const link of document.querySelectorAll('[data-asset]')) {
      const asset = assets.find(({ name }) => name.endsWith(`-${link.dataset.asset}`));
      if (asset) link.href = asset.browser_download_url;
    }
  })
  .catch(() => { /* Offline or rate limited: the built-in links still download the app. */ });
