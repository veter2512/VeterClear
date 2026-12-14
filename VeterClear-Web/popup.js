"use strict";
const hosts = ["claude.ai","www.claude.ai","api.claude.ai","auth.claude.ai","claude.com","www.claude.com","anthropic.com","www.anthropic.com","console.anthropic.com","platform.claude.com","api.anthropic.com","auth.anthropic.com","support.anthropic.com","support.claude.com","claudeusercontent.com","www.claudeusercontent.com"];
const origins = hosts.flatMap(h => ["https://"+h,"http://"+h]);
const button = document.getElementById("go");
const message = document.getElementById("status");
document.getElementById("hosts").textContent = hosts.join(", ");
button.onclick = () => {
  button.disabled = true;
  message.textContent = "Идёт очистка. Оставьте это окно открытым.";
  chrome.browsingData.remove({origins}, {
    cookies:true,cache:true,cacheStorage:true,fileSystems:true,indexedDB:true,
    localStorage:true,serviceWorkers:true,webSQL:true
  }, () => {
    const err = chrome.runtime.lastError;
    message.textContent = err ? "Ошибка очистки. "+err.message : "Браузер завершил операцию. Закройте браузер и повторите проверку в VeterClear.";
    button.disabled = false;
  });
};
