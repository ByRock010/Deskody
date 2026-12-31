const text = (name) => chrome.i18n.getMessage(name);
document.documentElement.lang = text("@@ui_locale").split("_")[0];
for (const element of document.querySelectorAll("[data-text]"))
  element.textContent = text(element.dataset.text);

const input = document.querySelector("#token");
const status = document.querySelector("#status");
chrome.storage.local.get("token").then(({ token }) => {
  input.value = token || "";
});
document.querySelector("form").addEventListener("submit", async (event) => {
  event.preventDefault();
  const token = input.value.trim();
  if (!/^[a-f0-9]{64}$/i.test(token)) {
    status.textContent = text("badKey");
    return;
  }
  await chrome.storage.local.set({ token });
  status.textContent = text("saved");
});
// What background.js stores in `connection`. Anything else means that no answer came.
const states = {
  Bağlı: "connected",
  "Eşleştirme anahtarını ve masaüstü köprüsünü kontrol edin.": "checkKey",
  "Bu eklenti için Deskody uygulamasını güncelleyin.": "updateApp",
};
setInterval(async () => {
  const { connection, lastSeen } = await chrome.storage.session.get([
    "connection",
    "lastSeen",
  ]);
  if (connection)
    status.textContent = text(
      connection === "Bağlı" && Date.now() - lastSeen > 10000
        ? "waiting"
        : states[connection] || "unreachable",
    );
}, 1500);
