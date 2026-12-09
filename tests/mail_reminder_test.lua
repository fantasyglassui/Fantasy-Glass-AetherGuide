-- Mail reminder (MailReminder.lua).
-- Run from the repo root: lua5.1 tests/mail_reminder_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "ReferenceWorld.lua", "Guidance.lua", "MailReminder.lua" })
local test, eq, fire, Engine, player = H.test, H.eq, H.fire, H.Engine, H.player
local MR = Engine.MailReminder
print("Mail reminder")

Engine.GuidanceData = { zoneLevels = {}, mailboxes = { [1429] = { 50, 50 } } }
local mail = false
HasNewMail = function() return mail end

test("no mail, no reminder", function()
    player.map, player.x, player.y = 1429, 0.5, 0.51
    eq(MR:Check(0), false, "quiet")
end)

test("mail and a mailbox close: one reminder, not again soon", function()
    mail = true
    eq(MR:Check(100), true, "told")
    eq(MR:Check(200), false, "not again so soon")
    player.x = 0.7
    eq(MR:Check(2000), false, "far from the box")
end)

test("mailboxes you open are remembered", function()
    player.x, player.y = 0.2, 0.2
    fire("MAIL_SHOW")
    eq(#MR:Boxes(1429), 2, "learned one")
    fire("MAIL_SHOW")
    eq(#MR:Boxes(1429), 2, "the same box isn't saved twice")
    player.x = 0.205
    eq(MR:Check(5000), true, "the learned box counts")
end)

H.done()
