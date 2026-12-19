// Highlights the download card of the visitor's system. The page works without it.
{
  const agent = navigator.userAgent;
  const os = /Android|iPhone|iPad/.test(agent) ? null
    : /Windows/.test(agent) ? 'windows'
    : /Macintosh/.test(agent) ? 'mac'
    : /Linux/.test(agent) ? 'linux' : null;
  if (os) document.querySelector(`[data-os="${os}"]`)?.classList.add('mine');
}
