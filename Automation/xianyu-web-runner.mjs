import { createHash } from "node:crypto";
import { readFile, writeFile } from "node:fs/promises";
import { chromium } from "playwright-core";

const args = new Map();
for (let index = 2; index < process.argv.length; index += 2) {
  args.set(process.argv[index], process.argv[index + 1]);
}

const mode = args.get("--mode") ?? "doctor";
const resultPath = args.get("--result");
const profilePath = args.get("--profile");
const taskPath = args.get("--task");
const chromePath =
  args.get("--chrome") ??
  "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";

if (!resultPath || !profilePath) {
  throw new Error("--result and --profile are required");
}

const task = taskPath
  ? JSON.parse(await readFile(taskPath, "utf8"))
  : { id: "xianyu-browser-session" };

function now() {
  return new Date().toISOString();
}

async function finish(outcome, values = {}) {
  const event = {
    taskID: task.id,
    outcome,
    occurredAt: now(),
    detail: values.detail ?? null,
    conversationURL: values.conversationURL ?? null,
    reply: values.reply ?? null,
    observedMessageFingerprints: values.observedMessageFingerprints ?? []
  };
  await writeFile(resultPath, JSON.stringify(event, null, 2), "utf8");
}

function isAllowedGoofishURL(value) {
  try {
    const url = new URL(value);
    return (
      url.protocol === "https:" &&
      (url.hostname === "goofish.com" || url.hostname.endsWith(".goofish.com"))
    );
  } catch {
    return false;
  }
}

async function loginRequired(page) {
  const explicitLoginText = await page
    .getByText("登录", { exact: true })
    .count()
    .catch(() => 0);
  if (explicitLoginText > 0) return true;
  for (const frame of page.frames()) {
    if (/login|passport|member/i.test(frame.url())) return true;
    const phoneInputs = await frame
      .getByPlaceholder(/手机号|验证码/)
      .count()
      .catch(() => 0);
    const agreement = await frame
      .getByRole("checkbox", { name: /已阅读并同意/ })
      .count()
      .catch(() => 0);
    if (phoneInputs > 0 || agreement > 0) return true;
  }
  return false;
}

async function waitForLogin(page, timeout = 10 * 60 * 1000) {
  const start = Date.now();
  while (Date.now() - start < timeout) {
    if (!(await loginRequired(page))) return true;
    await page.waitForTimeout(1000);
  }
  return false;
}

async function visibleComposer(page) {
  const selectors = [
    "textarea:visible",
    '[contenteditable="true"]:visible',
    'input[placeholder*="消息"]:visible',
    'input[placeholder*="聊"]:visible',
    'input[placeholder*="说"]:visible',
    'input[placeholder*="输入"]:visible'
  ];
  for (const selector of selectors) {
    const locator = page.locator(selector);
    const count = await locator.count();
    for (let index = count - 1; index >= 0; index -= 1) {
      const candidate = locator.nth(index);
      if (await candidate.isVisible().catch(() => false)) return candidate;
    }
  }
  return null;
}

async function openConversation(page) {
  let composer = await visibleComposer(page);
  if (composer) return composer;

  const names = [/我想要/, /联系卖家/, /聊一聊/, /发消息/];
  for (const name of names) {
    const candidates = [
      page.getByRole("button", { name }),
      page.getByRole("link", { name }),
      page.getByText(name, { exact: true })
    ];
    for (const candidate of candidates) {
      const count = await candidate.count().catch(() => 0);
      if (count === 0) continue;
      const target = candidate.first();
      if (!(await target.isVisible().catch(() => false))) continue;
      await target.click();
      await page.waitForTimeout(1200);
      composer = await visibleComposer(page);
      if (composer) return composer;
    }
  }
  return null;
}

async function composerValue(composer) {
  return composer.evaluate((element) => {
    if ("value" in element) return element.value;
    return element.innerText ?? element.textContent ?? "";
  });
}

async function fillComposer(composer, message) {
  await composer.click();
  await composer.fill(message);
}

function fingerprint(text, direction) {
  return createHash("sha256")
    .update(`${direction}\u001f${text}`)
    .digest("hex")
    .slice(0, 24);
}

async function visibleMessages(page) {
  const candidates = await page.evaluate(() => {
    const selector = [
      '[data-message-id]',
      '[data-role*="message"]',
      '[class*="message-content"]',
      '[class*="messageContent"]',
      '[class*="message-item"]',
      '[class*="messageItem"]',
      '[class*="msg-content"]',
      '[class*="msgContent"]',
      '[class*="bubble"]'
    ].join(",");
    const ignored = /^(消息|订单|发闲置|反馈|客服|回顶部|发送)$/;
    const seen = new Set();
    const values = [];
    for (const element of document.querySelectorAll(selector)) {
      const rect = element.getBoundingClientRect();
      const style = getComputedStyle(element);
      const text = (element.innerText ?? element.textContent ?? "")
        .replace(/\s+/g, " ")
        .trim();
      if (
        !text ||
        text.length > 2000 ||
        ignored.test(text) ||
        rect.width < 8 ||
        rect.height < 8 ||
        rect.bottom < 0 ||
        rect.top > innerHeight ||
        rect.right < 260 ||
        style.visibility === "hidden" ||
        style.display === "none"
      ) {
        continue;
      }
      const key = `${Math.round(rect.left)}:${Math.round(rect.top)}:${text}`;
      if (seen.has(key)) continue;
      seen.add(key);
      const paneCenter = Math.max(520, innerWidth * 0.61);
      values.push({
        text,
        direction: rect.left + rect.width / 2 >= paneCenter ? "outgoing" : "incoming",
        top: rect.top
      });
    }
    return values.sort((a, b) => a.top - b.top);
  });
  const deduplicated = new Map();
  for (const item of candidates) {
    const key = fingerprint(item.text, item.direction);
    deduplicated.set(key, { ...item, fingerprint: key });
  }
  return [...deduplicated.values()];
}

async function preparePage(context) {
  const pages = context.pages();
  const page = pages[0] ?? (await context.newPage());
  page.setDefaultTimeout(15_000);
  await page.bringToFront();
  return page;
}

const context = await chromium.launchPersistentContext(profilePath, {
  executablePath: chromePath,
  headless: false,
  viewport: null,
  ignoreDefaultArgs: [
    "--no-sandbox",
    "--password-store=basic",
    "--use-mock-keychain"
  ],
  args: ["--start-maximized"]
});

try {
  const page = await preparePage(context);

  if (mode === "doctor" || mode === "login") {
    await page.goto("https://www.goofish.com/im", {
      waitUntil: "domcontentloaded",
      timeout: 30_000
    });
    await page.waitForTimeout(1500);
    if (mode === "doctor") {
      await finish((await loginRequired(page)) ? "loginRequired" : "ready", {
        detail: (await loginRequired(page))
          ? "浏览器助手可启动，等待本人登录闲鱼"
          : "浏览器助手与闲鱼消息页已连通"
      });
    } else {
      const ready = await waitForLogin(page);
      await finish(ready ? "ready" : "loginRequired", {
        detail: ready
          ? "闲鱼登录完成，浏览器助手已就绪"
          : "等待登录超时；未勾选协议、未提交验证码，也未保存任何账号字段"
      });
    }
  } else {
    if (!task.targetURL || !isAllowedGoofishURL(task.targetURL)) {
      await finish("blocked", { detail: "任务目标不是闲鱼官方 HTTPS 页面" });
    } else {
      const target =
        mode === "poll" && task.conversationURL && isAllowedGoofishURL(task.conversationURL)
          ? task.conversationURL
          : task.targetURL;
      await page.goto(target, { waitUntil: "domcontentloaded", timeout: 30_000 });
      await page.waitForTimeout(1800);

      if (await loginRequired(page)) {
        await finish("loginRequired", {
          detail: "请在已打开的官方闲鱼窗口中本人登录；助手不会勾选协议或填写验证码"
        });
      } else if (mode === "poll") {
        const currentPath = new URL(page.url()).pathname;
        if (!task.conversationURL || !currentPath.startsWith("/im")) {
          await openConversation(page);
          await page.waitForTimeout(1200);
        }
        const known = new Set(task.observedMessageFingerprints ?? []);
        const started = Date.now();
        let found = null;
        let messages = [];
        while (Date.now() - started < 60_000) {
          messages = await visibleMessages(page);
          found = [...messages]
            .reverse()
            .find(
              (item) =>
                item.direction === "incoming" &&
                !known.has(item.fingerprint) &&
                item.text !== task.message
            );
          if (found) break;
          await page.waitForTimeout(3000);
        }
        if (found) {
          await finish("replyCaptured", {
            detail: "已从当前官方闲鱼会话的可见消息气泡导入新回复",
            conversationURL: page.url(),
            reply: found.text,
            observedMessageFingerprints: messages.map((item) => item.fingerprint)
          });
        } else {
          await finish("noReply", {
            detail: "本轮未发现新的可见卖家回复",
            conversationURL: page.url(),
            observedMessageFingerprints: messages.map((item) => item.fingerprint)
          });
        }
      } else {
        const composer = await openConversation(page);
        if (!composer) {
          await finish("blocked", {
            detail: "未识别到官方页面的联系卖家入口或消息输入框；可能遇到风控、商品下架或页面改版"
          });
        } else {
          const messagesBeforeSending = await visibleMessages(page);
          const knownBeforeSending = new Set(
            messagesBeforeSending.map((item) => item.fingerprint)
          );
          await fillComposer(composer, task.message);
          const filled = (await composerValue(composer)).trim();
          if (!filled) {
            await finish("blocked", { detail: "找到输入框但未能填入核验草稿" });
          } else {
            const deadline = Date.now() + 15 * 60 * 1000;
            let sent = false;
            while (Date.now() < deadline) {
              const value = (await composerValue(composer).catch(() => "")).trim();
              if (!value) {
                const body = (await page.locator("body").innerText()).replace(/\s+/g, " ");
                const marker = task.message.replace(/\s+/g, " ").slice(0, 32);
                if (marker && body.includes(marker)) {
                  sent = true;
                  break;
                }
              }
              await page.waitForTimeout(1000);
            }
            const messages = await visibleMessages(page);
            const safelyObserved = messages.filter(
              (item) =>
                item.direction === "outgoing" ||
                knownBeforeSending.has(item.fingerprint)
            );
            await finish(sent ? "sent" : "draftFilled", {
              detail: sent
                ? "已检测到你在官方闲鱼页面点击发送"
                : "草稿已填入；15 分钟内未检测到本人点击发送，因此没有记为已发送",
              conversationURL: page.url(),
              observedMessageFingerprints: safelyObserved.map(
                (item) => item.fingerprint
              )
            });
          }
        }
      }
    }
  }
} catch (error) {
  await finish("blocked", {
    detail: error instanceof Error ? error.message : String(error)
  });
} finally {
  await context.close();
}
