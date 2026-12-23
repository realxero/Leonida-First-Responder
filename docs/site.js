'use strict';

document.documentElement.classList.add('js');

const menuButton = document.querySelector('.menu-toggle');
const nav = document.getElementById('site-nav');
if (menuButton && nav) {
  const setMenu = (open) => {
    nav.classList.toggle('is-open', open);
    menuButton.setAttribute('aria-expanded', String(open));
  };
  menuButton.addEventListener('click', () => setMenu(menuButton.getAttribute('aria-expanded') !== 'true'));
  nav.addEventListener('click', (event) => {
    if (event.target.closest('a')) setMenu(false);
  });
  document.addEventListener('keydown', (event) => {
    if (event.key === 'Escape' && menuButton.getAttribute('aria-expanded') === 'true') {
      setMenu(false);
      if (menuButton.getClientRects().length) menuButton.focus();
    }
  });
}

const languageGroup = document.querySelector('[data-radio-languages]');
const audio = document.getElementById('radio-audio');
const audioLabel = document.querySelector('[data-audio-label]');
if (languageGroup && audio && audioLabel) {
  languageGroup.addEventListener('click', (event) => {
    const choice = event.target.closest('button[data-audio]');
    if (!choice || choice.getAttribute('aria-pressed') === 'true') return;
    audio.pause();
    audio.src = choice.dataset.audio;
    audio.load();
    audioLabel.textContent = choice.dataset.label;
    for (const button of languageGroup.querySelectorAll('button[data-audio]')) {
      button.setAttribute('aria-pressed', String(button === choice));
    }
  });
}

const downloads = document.querySelectorAll('[data-download]');
const versions = document.querySelectorAll('[data-version]');
if (downloads.length || versions.length) {
  const repo = 'Fritix8477/leonida-dispatch';
  const downloadPrefix = `https://github.com/${repo}/releases/download/`;
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 8000);
  fetch(`https://api.github.com/repos/${repo}/releases/latest`, { signal: controller.signal })
    .then((response) => {
      if (!response.ok) throw new Error('Release unavailable');
      return response.json();
    })
    .then((release) => {
      const installer = release.assets?.find((asset) =>
        /^LeonidaDispatchLauncher-.*\.exe$/i.test(asset.name) &&
        typeof asset.browser_download_url === 'string' &&
        asset.browser_download_url.startsWith(downloadPrefix)
      );
      if (installer) {
        for (const link of downloads) link.href = installer.browser_download_url;
      }
      if (typeof release.tag_name === 'string' && /^v?\d+(?:\.\d+){2}-fr\.\d+\.\d+$/i.test(release.tag_name)) {
        for (const label of versions) label.textContent = release.tag_name.split('-').at(-1).toUpperCase();
      }
    })
    .catch(() => {
      // The static release link works even if the GitHub API is unavailable.
    })
    .finally(() => clearTimeout(timeout));
}
