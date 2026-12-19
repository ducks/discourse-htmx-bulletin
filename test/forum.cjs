const { chromium } = require("playwright");
const assert = require("node:assert/strict");
const { test } = require("node:test");
const fs = require("node:fs");
const baseURL = "http://127.0.0.1:4567";
const account = process.env.WRITE_TEST ? JSON.parse(fs.readFileSync(0, "utf8")) : null;

for (const js of [true, false]) {
  test(js ? "HTMX navigation" : "HTML navigation", async t => {
    const browser = await chromium.launch({ executablePath: process.env.CHROMIUM });
    t.after(() => browser.close());
    const page = await browser.newPage({ baseURL, javaScriptEnabled: js, viewport: {width: js ? 1024 : 390, height: 830} });
    page.setDefaultTimeout(20000);
    page.on("pageerror", e => console.error(e.message));
    page.on("console", msg => { if (msg.type() === "error") console.log(msg.text().slice(0,120)); });
    page.on("response", r => { if (r.status() >= 400) console.log(r.status(), r.url()) });
    await page.goto("/");
    await page.locator(".forums .name").first().waitFor();
    if (js) assert(await page.evaluate(() => !!window.htmx));
    const snap = async name => {
      if (process.env.SCREENSHOTS) await page.screenshot({path: "screenshots/" + name + (js ? "" : "-mobile") + ".png", fullPage:true});
      assert(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth));
    };
    await snap("index");
    await page.locator(".forums .name").first().click();
    await page.locator(".toolbar").waitFor();
    await snap("threads");
    const next = page.locator(".pages a").first();
    if (await next.count()) {
      await next.click();
      await page.waitForURL(/page=2/);
      await page.locator(".pages a").first().click();
      await page.waitForURL(/page=1/);
    }
    await page.locator("tbody .name").first().click();
    await page.waitForSelector("article");
    await snap("thread");
    if (!account) return;
    await page.fill("[name=login]", account.login);
    await page.fill("[name=password]", account.password);
    await page.click(".credentials button");
    await page.waitForSelector("form[action='/logout']");
    if (!js) {
      // Respect the demo forum’s posting cooldown between the two write tests.
      await new Promise(resolve => setTimeout(resolve, 12000));
      await page.click("nav a[href='/new']");
      await page.selectOption("select[name=forum]", { label: "Outdoors" });
      const title = "How do you protect lenses on wet trails? " + Date.now();
      await page.fill("input[name=title]", title);
      await page.fill("textarea", "Is a dry bag enough on a long hike in the rain or should I bring a hard case? Trip " + Date.now());
      await page.click("form[action='/new'] button");
      await page.locator("h2").filter({hasText:title}).waitFor();
      await page.click("form[action='/logout'] button");
      await page.waitForSelector(".credentials");
      return;
    }
    await page.locator(".forums .name").first().click();
    await page.locator(".toolbar").waitFor();
    await page.locator("tbody .name").first().click();
    await page.waitForSelector("article");

    await page.waitForSelector("#compose");
    const like = page.locator(".controls button").first();
    if (await like.count()) {
      const label = await like.textContent();
      await like.click();
      await page.waitForFunction(l => document.querySelector(".controls button")?.textContent !== l, label);
      await like.click();
      await page.waitForFunction(l => document.querySelector(".controls button")?.textContent === l, label);
    }
    await page.locator(".quote").first().click();
    const message = "The route photos look great. Which lens did you pack? " + Date.now();
    await page.fill("#compose textarea", message);
    await page.click("#compose button");
    await page.locator("article").filter({hasText:message}).locator("blockquote").first().waitFor();
    await page.click("form[action='/logout'] button");
    await page.waitForSelector(".credentials");
  });
}
