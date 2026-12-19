document.addEventListener("input", event => {
  const form = event.target.form;
  if (form?.elements.elapsed) form.dataset.started ||= Date.now();
});
document.addEventListener("submit", event => {
  const form = event.target;
  if (form.dataset.started) form.elements.elapsed.value = Date.now() - form.dataset.started;
}, true);
document.addEventListener("click", event => {
  if (!event.target.matches(".quote")) return;
  event.preventDefault();
  event.target.parentNode.querySelector("input[type=checkbox]").checked = true;
  document.querySelector("#compose textarea").focus();
});
