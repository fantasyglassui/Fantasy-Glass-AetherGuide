"""Traditional Chinese, converted from zh_cn.py with OpenCC (s2twp: Taiwan wording)."""
import importlib.util, pathlib
import opencc

_spec = importlib.util.spec_from_file_location("zh_cn", pathlib.Path(__file__).with_name("zh_cn.py"))
_cn = importlib.util.module_from_spec(_spec); _spec.loader.exec_module(_cn)
_cc = opencc.OpenCC("s2twp")


def _tw(v):
    if v is None:
        return None
    if isinstance(v, str):
        # keep markup and links untouched: only convert text outside tags
        import re
        return re.sub(r"(<[^>]*>)|([^<]+)", lambda m: m.group(1) or _cc.convert(m.group(2)), v)
    if isinstance(v, dict):
        return {k: _tw(x) for k, x in v.items()}
    return v


T = [_tw(x) for x in _cn.T]
# Forever's own names and brand words stay as they are
T[2] = "語言"
JS = _tw(_cn.JS)
EXTRA = _tw(_cn.EXTRA)

# 3.2: one AetherGuide_Content folder.
EXTRA.update({
 "Unzip your download into <code>Interface/AddOns</code> in your WoW: Forever folder, next to the <code>AetherGuide</code> folder.": "把下載的檔案解壓縮到 WoW: Forever 資料夾裡的 <code>Interface/AddOns</code>，放在 <code>AetherGuide</code> 資料夾旁邊。",
 "Put the <code>AetherGuide_Content</code> folder from your download in <code>World of Warcraft\\_forever_\\Interface\\AddOns</code>, next to the free <code>AetherGuide</code> folder, and restart WoW. The <a href=\"install.html\">install guide</a> walks through it step by step, including what to check if it doesn't show up.": "把下載中的 <code>AetherGuide_Content</code> 資料夾放到 <code>World of Warcraft\\_forever_\\Interface\\AddOns</code>，放在免費的 <code>AetherGuide</code> 資料夾旁邊，然後重新啟動 WoW。<a href=\"install.html\">安裝指南</a>會一步步帶你完成，也說明了沒出現時該檢查什麼。",
 "In short: put the <code>AetherGuide_Content</code> folder from your download in <code>World of Warcraft\\_forever_\\Interface\\AddOns</code>, next to the free <code>AetherGuide</code> folder, then restart WoW.": "簡單說：把下載中的 <code>AetherGuide_Content</code> 資料夾放到 <code>World of Warcraft\\_forever_\\Interface\\AddOns</code>，放在免費的 <code>AetherGuide</code> 資料夾旁邊，然後重新啟動 WoW。",
 "The free download is one folder, <code>AetherGuide</code>. If you install by hand, it goes in the same AddOns folder as step 2.": "免費下載只有一個資料夾，<code>AetherGuide</code>。手動安裝的話，它也放在第 2 步的 AddOns 資料夾裡。",
 "Unzip your download into AddOns": "把下載解壓縮到 AddOns",
 "Your download link gives you one zip with everything you own: the campaign and any packs. On Windows, right-click the zip and choose <strong>Extract All</strong>. On a Mac, double-click it. Then move the <code>AetherGuide_Content</code> folder it contains into AddOns.": "下載連結會給你一個 zip，包含你擁有的全部內容：戰役和各個擴充包。在 Windows 上，右鍵點擊 zip 並選擇<strong>全部解壓縮</strong>。在 Mac 上，按兩下它。然後把其中的 <code>AetherGuide_Content</code> 資料夾移到 AddOns。",
 "Watch out for an extra folder level. If you see <code>AddOns\\AetherGuide_Content\\AetherGuide_Content\\…</code>, move the inner <code>AetherGuide_Content</code> folder up into AddOns and delete the empty one.": "注意多出來的一層資料夾。如果看到 <code>AddOns\\AetherGuide_Content\\AetherGuide_Content\\…</code>，把裡面的 <code>AetherGuide_Content</code> 資料夾移到 AddOns，再刪掉空的那個。",
 "Had AetherGuide before 3.2? Delete the old folders: <code>AetherGuide_Starter</code>, every <code>AetherGuide_Campaign</code> folder and any pack folders, like <code>AetherGuide_Gold</code>. In game, AetherGuide lists any that are left.": "3.2 之前用過 AetherGuide？刪掉舊資料夾：<code>AetherGuide_Starter</code>、所有 <code>AetherGuide_Campaign</code> 資料夾，以及擴充包資料夾，例如 <code>AetherGuide_Gold</code>。進遊戲後，AetherGuide 會列出還剩下的。",
 "At character select, click <strong>AddOns</strong> in the bottom-left corner. Tick <strong>AetherGuide</strong> and <strong>AetherGuide - Content</strong>. If either says it's out of date, tick <strong>Load out of date AddOns</strong> at the top of the list.": "在角色選擇畫面，點擊左下角的<strong>插件</strong>。勾選 <strong>AetherGuide</strong> 和 <strong>AetherGuide - Content</strong>。如果顯示已過期，勾選清單頂部的<strong>載入過期插件</strong>。",
 "Open your download link again. It always gives you the newest version, which is why we ask you to bookmark it. Delete the old <code>AetherGuide_Content</code> folder from AddOns, unzip the new one in its place and restart WoW. Your progress and settings are kept, because WoW saves them separately from the add-on folder.": "再次打開你的下載連結。它總是給你最新版本，所以我們請你把它加入書籤。從 AddOns 刪掉舊的 <code>AetherGuide_Content</code> 資料夾，在原處解壓縮新的，然後重新啟動 WoW。你的進度和設定都會保留，因為 WoW 把它們和插件資料夾分開儲存。",
 "<strong>Folder inside a folder.</strong> <code>AetherGuide_Content.toc</code> has to sit directly inside <code>AddOns\\AetherGuide_Content</code>. See the end of step 3.": "<strong>資料夾套資料夾。</strong><code>AetherGuide_Content.toc</code> 必須直接位於 <code>AddOns\\AetherGuide_Content</code> 裡。見第 3 步末尾。"
})
EXTRA.update({"A copy of the in-game tracker and arrow, stepping through Westfall.": "遊戲內追蹤器和箭頭的復刻，一步步走過西部荒野。"})

# Names that stay as they are, and the homepage tracker (buttons as in the add-on's locale).
EXTRA.update({
 "<img alt=\"\" height=\"40\" src=\"logo.svg\" width=\"40\"/>\n<span>AetherGuide</span>": "<img alt=\"\" height=\"40\" src=\"logo.svg\" width=\"40\"/>\n<span>AetherGuide</span>",
 "Discord": "Discord",
 "Fantasy Glass UI": "Fantasy Glass UI",
 "Warcrest": "Warcrest",
 "email-forwarding@fantasyglassui.com": "email-forwarding@fantasyglassui.com",
 "Next &gt;": "下一步 &gt;",
 "&lt; Prev": "&lt; 上一步",
 "<span class=\"tag\" id=\"t-tag\">Accept:</span><span id=\"t-quest\">The People's Militia</span>": "<span class=\"tag\" id=\"t-tag\">接受：</span><span id=\"t-quest\">人民軍</span>",
 "Accept The People's Militia from Gryan Stoutmantle at Sentinel Hill.": "在哨兵嶺從格里安·斯托曼處接受人民軍任務。",
})
# 4.1: the homepage's Help translate section.
EXTRA.update({
 "Help translate": "幫忙翻譯",
 "AetherGuide speaks nine languages besides English: German, French, Spanish (Spain and Latin America), Portuguese, Russian, Korean, and Chinese (simplified and traditional). They were machine-translated, so some words will be off.": "除英語外，AetherGuide 還支援九種語言：德語、法語、西班牙語（西班牙和拉丁美洲）、葡萄牙語、俄語、韓語和中文（簡體和繁體）。這些都是機器翻譯的，所以有些詞會不準確。",
 "Play in one of them? Help fix it: open an issue or a pull request on the <a href=\"https://github.com/fantasyglassui/Fantasy-Glass-AetherGuide\">public repository</a> with corrections for your language. Each language has its own file in the <a href=\"https://github.com/fantasyglassui/Fantasy-Glass-AetherGuide/tree/main/Locales\">Locales folder</a>. More on the <a href=\"translate.html\">translation page</a>.": "你用其中一種語言玩？幫忙改進：在<a href=\"https://github.com/fantasyglassui/Fantasy-Glass-AetherGuide\">公開儲存庫</a>開一個 issue 或 pull request，附上你的語言的修正。每種語言在<a href=\"https://github.com/fantasyglassui/Fantasy-Glass-AetherGuide/tree/main/Locales\">Locales 資料夾</a>裡都有自己的檔案。更多內容見<a href=\"translate.html\">翻譯頁面</a>。"
})

# 4.5 audit-ux: safety, small helps and accessibility cards.
EXTRA.update({'Keeps you safe': '保護你的安全', 'A danger rating and patrol warnings under risky steps, an arrow that turns red near elites, and a short report of what hit you when you die. On Hardcore characters, a safe spot for every step, a low health sound and an overpull warning.': '危險步驟下方的危險等級和巡邏警告、靠近精英時變紅的箭頭，以及死亡時簡短說明是什麼擊中了你。硬核角色還有每個步驟的安全地點、低生命提示音和怪物過多警告。', 'Small helps on the way': '一路上的小幫手', 'It tells you when someone else tagged your quest monster, when a quest item is left on a corpse, when your quest log is about to fill up, when to mount up, and when running beats a flight, swimming is shorter or waiting for your Hearthstone gets you there sooner.': '當別人搶先標記了你的任務怪、任務物品留在屍體上、任務日誌快滿、該上坐騎，以及跑步比飛行快、游泳更近或等爐石更早到達時，它都會告訴你。', 'Easy to see and hear': '看得清，聽得見', 'Color-blind palettes, a dyslexia-friendly font, larger text, reduced motion, a left-handed layout and a sound for each kind of step. Quiet chat or lite mode when you want less.': '色盲配色、適合閱讀障礙的字型、更大的文字、減少動畫、左手佈局，以及每種步驟的提示音。想少一點時可用安靜聊天或精簡模式。'})
