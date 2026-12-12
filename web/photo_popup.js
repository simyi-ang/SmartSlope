function setupPhotoPopup(layer, focus, restoreTraffic) {
  const byId = id => document.getElementById(id);
  const popup = byId('photoPopup'), thumb = byId('directThumb');
  const choice = byId('directKind'), info = byId('directInfo'), picker = byId('directFile');
  let generation = 0, activeUrl = '', ownedUrl = '';
  function close() {
    if (popup.hidden) return;
    generation++;
    popup.hidden = true;
    layer.show('', '');
    restoreTraffic();
    thumb.removeAttribute('src');
    if (ownedUrl) URL.revokeObjectURL(ownedUrl);
    activeUrl = ownedUrl = '';
  }
  function open(url, label, local = false) {
    close();
    const request = ++generation;
    if (local) ownedUrl = url;
    popup.hidden = false;
    byId('left').scrollTop = 0;
    info.textContent = 'Opening photo…';
    choice.value = '';
    choice.disabled = true;
    const image = new Image();
    const external = !local && new URL(url, location.href).origin !== location.origin;
    if (external) image.crossOrigin = 'anonymous';
    image.onload = async () => {
      if (request !== generation) return;
      thumb.src = url;
      info.textContent = 'Checking photo relevance… First use downloads the vision model.';
      const result = await assessPhoto(image);
      if (request !== generation) return;
      if (!result.kind) {
        info.textContent = result.error;
        return;
      }
      activeUrl = url;
      choice.disabled = false;
      choice.value = result.kind;
      info.textContent = label + ' · illustrative scenario';
      focus();layer.show(url, choice.value);
    };
    image.onerror = () => {
      if (request !== generation) return;
      if (image.hasAttribute('crossorigin')) {
        image.removeAttribute('crossorigin');image.src = url;return;
      }
      info.textContent = 'Photo could not open. Check its address or choose a local image.';
    };
    image.src = url;
  }
  byId('directPhoto').onclick = () => picker.click();
  picker.onchange = () => {
    const file = picker.files[0];
    if (file) open(URL.createObjectURL(file),file.name,true);
    picker.value = '';
  };
  byId('closePhoto').onclick = close;
  choice.onchange = () => { if (activeUrl) {focus();layer.show(activeUrl,choice.value); } };
  return {open,close};
}
