local _, addon = ...
local Mail, storage = {}, addon.CharacterStorage
addon.CharacterMail = Mail

local DAY = 86400
local listeners = {}
function Mail.Listen(callback) listeners[#listeners+1] = callback end
local function Changed(kind)
    for _,listener in ipairs(listeners) do listener(kind) end
end
local options, opened, sending, draft, queued, hookedButton
local function Plain(v, kind)
    return (not issecretvalue or not issecretvalue(v)) and type(v) == kind
end

local function Number(v)
    return Plain(v,"number") and v >= 0 and v < math.huge
end

local function Now()
    local stamp = GetServerTime and GetServerTime()
    if Number(stamp) and stamp > 0 then return stamp end
end

-- Account inboxes already contain sent and observed items. Guildmates have
-- no readable inbox, so keep only recipe IDs and their estimated deadlines.
local guildRecipes, guildExpiry, inboxExpiry = {}, math.huge, math.huge
local inboxIndex = setmetatable({}, {__mode="k"})

local function Prune(now)
    if not now then return end
    guildExpiry = math.huge
    for identity, items in pairs(guildRecipes) do
        for id, expires in pairs(items) do
            if expires <= now then items[id] = nil
            else guildExpiry = math.min(guildExpiry, expires) end
        end
        if not next(items) then guildRecipes[identity] = nil end
    end
end

local function InboxItems(mail)
    local index = inboxIndex[mail]
    if not index then
        index = {}
        for _, message in ipairs(mail.messages) do
            for _, item in ipairs(message.items) do
                index[item.id] = math.max(index[item.id] or 0, message.expires)
            end
        end
        inboxIndex[mail] = index
    end
    return index
end

function Mail.HasItem(identity, id, now)
    if not identity or not id then return false end
    local items = guildRecipes[identity]
    local account = storage.Account()
    local record = account and account.characters[identity]
    local mail = record and record.mail
    local expires = mail and InboxItems(mail)[id]
    if not expires and not (items and items[id]) then return false end
    now = now or Now()
    if not now then return false end
    if expires and expires > now then
        inboxExpiry = math.min(inboxExpiry, expires)
        return true
    end
    return (items and items[id] or 0) > now
end

local function AttachmentsChanged(previous, current)
    local old, new = previous and InboxItems(previous) or {}, InboxItems(current)
    for id, expires in pairs(new) do
        if old[id] ~= expires then return true end
    end
    for id in pairs(old) do
        if not new[id] then return true end
    end
end

local function Item(link,name,id,icon,count,quality)
    link = Plain(link,"string") and link or nil
    if not Number(id) then id = link and tonumber(link:match("item:(%d+)")) end
    if not id or id == 0 or not Number(count) or count < 1 then return end
    return {id=id, link=link, count=count, icon=Number(icon) and icon or nil,
        name=Plain(name,"string") and name or nil, quality=Number(quality) and quality or nil}
end

-- Keep letters separate from the expiring inventory snapshot. Never call
-- GetInboxText during a scan, since that can mark unopened mail as read.
local pendingLetter, hookedReader
local function Letter(name, subject, body)
    if not Plain(name,"string") or not name:find("%S") or not Plain(subject,"string")
        or not Plain(body,"string") or not body:find("%S") then return end
    return {name=name, subject=subject, body=body}
end

local function SaveLetter(letter, days)
    local record, now = storage.Current(), Now()
    if not record or not now then return end
    local history = record.mailHistory or {}
    if days then
        -- Inbox indices shift as mail is collected. Match rereads by the
        -- estimated delivery deadline, allowing for rounded days remaining.
        letter.deadline = now + math.floor(days * DAY)
        for _, old in ipairs(history) do
            if old.deadline and math.abs(old.deadline - letter.deadline) <= 120
                and old.name == letter.name and old.subject == letter.subject and old.body == letter.body then return end
        end
    else
        letter.sent = true
    end
    letter.at = now
    table.insert(history, 1, letter)
    if #history > 100 then table.remove(history) end
    record.mailHistory = history
    Changed("history")
end

function Mail.ClearHistory(record)
    record.mailHistory = nil
    Changed("history")
end

local function ReadOpenLetter(reader)
    if not opened or (reader.IsForbidden and reader:IsForbidden()) or not reader:IsShown() then return end
    local index = _G.InboxFrame and _G.InboxFrame.openMailID
    local body = _G.OpenMailBodyText
    if not Number(index) or index < 1 or not body or (body.IsForbidden and body:IsForbidden()) then return end
    local _,_,sender,subject,_,_,days = _G.GetInboxHeaderInfo(index)
    if not Number(days) then return end
    local letter = Letter(sender, subject, body:GetText())
    if letter then SaveLetter(letter, days) end
end

local function HookReader()
    local reader = _G.OpenMailFrame
    if not reader or reader == hookedReader or (reader.IsForbidden and reader:IsForbidden()) then return end
    -- The first Update precedes Show. Switching letters can update in place.
    local function CaptureOpenLetter() pcall(ReadOpenLetter, reader) end
    if reader.HookScript then reader:HookScript("OnShow", CaptureOpenLetter) end
    if hooksecurefunc and reader.Update then hooksecurefunc(reader, "Update", CaptureOpenLetter) end
    hookedReader = reader
end

local function ReadMessage(index, now)
    local _,_,_,_,money,cod,days,count = _G.GetInboxHeaderInfo(index)
    if not Number(days) or not Number(money) or not Number(cod)
        or (issecretvalue and issecretvalue(count)) then return end
    local message = {items={}, money=money, cod=cod, expires=now+math.floor(days*DAY+.5)}
    if count and count ~= 0 then
        for slot=1,_G.ATTACHMENTS_MAX_RECEIVE or 12 do
            local link = _G.GetInboxItemLink and _G.GetInboxItemLink(index,slot)
            local item = Item(link,_G.GetInboxItem(index,slot))
            if item then message.items[#message.items+1] = item end
        end
        if #message.items < (Number(count) and count or 1) then return end
    end
    return message
end

local function Signature(message)
    local parts = {}
    for _,item in ipairs(message.items) do parts[#parts+1] = item.id.."x"..item.count end
    table.sort(parts)
    return message.money.."/"..message.cod.."/"..table.concat(parts,",")
end

local function Earlier(a,b) return a.expires < b.expires end

-- Match each sent package once, even if several contained identical stacks.
-- An incomplete inbox cannot disprove the existence of a previously seen
-- package. Keep the unseen remainder until WoW supplies a complete scan.
local function Reconcile(previous, messages, partial, now)
    local seen = {}
    for _,message in ipairs(messages) do
        local id = Signature(message)
        seen[id] = (seen[id] or 0)+1
    end
    for _,old in ipairs(previous or {}) do
        local id = Signature(old)
        if (seen[id] or 0) > 0 then
            seen[id] = seen[id]-1
        elseif old.expires > now and (partial or old.sent and now-old.sent < 3600) then
            messages[#messages+1] = old
        end
    end
    table.sort(messages,Earlier)
end

local function Scan()
    local record, now = storage.Current(), Now()
    if not record or not now or not _G.GetInboxNumItems then return end
    local count,total = _G.GetInboxNumItems()
    if not Number(count) or (issecretvalue and issecretvalue(total)) then return end
    local partial = Number(total) and total > count
    local messages = {}
    for i=1,count do
        local message = ReadMessage(i,now)
        if not message then return end
        if message.expires > now then messages[#messages+1] = message end
    end
    local previous = record.mail
    Reconcile(previous and previous.messages,messages,partial,now)
    record.mail = {at=now, messages=messages, partial=partial}
    Changed(AttachmentsChanged(previous, record.mail) and "attachments" or nil)
    return true
end

local function QueueScan()
    if queued or not opened then return end
    local token = {}
    queued = token
    local function Refresh()
        if queued ~= token then return end
        queued = nil
        local ok, done = pcall(Scan)
        if not ok or not done then
            queued = token
            C_Timer.After(.5,function()
                if queued == token then queued = nil pcall(Scan) end
            end)
        end
    end
    C_Timer.After(.1,Refresh)
end

local function Normalize(s)
    return (s:lower():gsub("[%s%-']",""))
end

local function Recipient(address)
    if not Plain(address,"string") then return end
    local name, realm = address:match("^%s*([^%-]-)%s*%-(.+)$")
    name = (name or address):match("^%s*(.-)%s*$"):lower()
    local result
    for _, entry in ipairs(storage.Characters()) do
        local r = entry.record
        local matches = realm and r.realmVerified and Normalize(r.realm) == Normalize(realm)
            or not realm and storage.SameRealm(entry.key,r.realm)
        if matches and (storage.CharacterName(r):lower() == name or r.name:lower() == name) then
            if result or entry.current then return end
            result = r
        end
    end
    return result
end

local function Attachments()
    if not _G.GetSendMailItem then return end
    local items = {}
    for slot=1,_G.ATTACHMENTS_MAX_SEND or 12 do
        local link = _G.GetSendMailItemLink and _G.GetSendMailItemLink(slot)
        local item = Item(link,_G.GetSendMailItem(slot))
        if item then items[#items+1] = item end
    end
    if #items > 0 then return items end
end

local function Amount(fn)
    local value = fn and fn()
    return Number(value) and value or 0
end

-- Only the item and address persist in the queue. Edited drafts stay
-- transient until the game confirms a send.
local prepared, submitted, prepareToken
local empty = {}
function Mail.CraftRequests()
    local record = storage.Current()
    return record and record.craftRequests or empty
end

function Mail.CraftRequest(id)
    for _, request in ipairs(Mail.CraftRequests()) do
        if request.id == id then return request end
    end
end

local function DraftFields()
    local frame = _G.MailFrame
    if not (frame and frame:IsShown()) then return end
    local to, title, body = _G.SendMailNameEditBox, _G.SendMailSubjectEditBox, _G.SendMailBodyEditBox
    if not (to and title and body) then return end
    for _, box in ipairs({to, title, body}) do
        if box.IsForbidden and box:IsForbidden() then return end
    end
    return to, title, body
end

local function EmptyDraft()
    local to, title, body = DraftFields()
    if not to then return false end
    for _, box in ipairs({to, title, body}) do
        local text = box:GetText()
        if not Plain(text, "string") or text ~= "" then return false end
    end
    for slot=1,_G.ATTACHMENTS_MAX_SEND or 12 do
        local item = _G.HasSendMailItem and _G.HasSendMailItem(slot)
            or _G.GetSendMailItem and _G.GetSendMailItem(slot)
        if item or _G.GetSendMailItemLink and _G.GetSendMailItemLink(slot) then return false end
    end
    if _G.SendMailMoney and _G.MoneyInputFrame_GetCopper and _G.MoneyInputFrame_GetCopper(_G.SendMailMoney) ~= 0 then return false end
    return Amount(_G.GetSendMailMoney) == 0 and Amount(_G.GetSendMailCOD) == 0
end

local function PrepareNext()
    if not opened or prepared or prepareToken or not Mail.CraftRequests()[1] then return end
    local token = {}
    prepareToken = token
    -- Let Blizzard finish opening the mailbox or resetting the previous send.
    C_Timer.After(0, function()
        if token ~= prepareToken then return end
        prepareToken = nil
        local request = Mail.CraftRequests()[1]
        if not opened or not request or not EmptyDraft() then return end
        local tab = _G.MailFrameTab2
        if not tab or not tab:IsShown() or not _G.SendMailFrame then return end
        if not _G.SendMailFrame:IsShown() then
            if not _G.MailFrameTab_OnClick then return end
            _G.MailFrameTab_OnClick(tab, 2)
        end
        if not _G.SendMailFrame:IsShown() or _G.SendMailFrame.sendMode == "reply" or not EmptyDraft() then return end
        local to, title, body = DraftFields()
        local subject = "Craft request - " .. request.name
        if #subject > 64 then subject = "Craft request" end
        local message = "Hi! Could you craft " .. request.name .. " for me and mail it back? "
            .. "Please let me know what materials you need and how much it would cost. Thanks!"
        prepared = {request=request, subject=subject, body=message}
        to:SetText(request.address)
        title:SetText(subject)
        body:SetText(message)
        if to.ClearFocus then to:ClearFocus() end
    end)
end

function Mail.QueueCraftRequest(id, name, address)
    local record = storage.Current()
    if not record or not Number(id) or not Plain(name, "string") or not Plain(address, "string")
        or address == "" or Mail.CraftRequest(id) then return end
    record.craftRequests = record.craftRequests or {}
    table.insert(record.craftRequests, {id=id, name=name, address=address})
    Changed("craftRequests")
    PrepareNext()
end

function Mail.CancelCraftRequest(request)
    local list = Mail.CraftRequests()
    for i, entry in ipairs(list) do
        if entry == request then
            table.remove(list, i)
            if prepared and prepared.request == entry then prepared = nil end
            Changed("craftRequests")
            return
        end
    end
end

local function CaptureRequest(address, subject, body)
    submitted = nil
    if not prepared or not Plain(address, "string") then return end
    if address:match("^%s*(.-)%s*$"):lower() == prepared.request.address:lower()
        and ((Plain(subject, "string") and subject == prepared.subject)
            or (Plain(body, "string") and body == prepared.body)) then
        submitted = prepared.request
    end
end

local function GuildRecipient(address)
    local finder, roster = addon.GuildFinder, addon.GuildRoster
    if not (finder and finder.GuildRoster and roster) then return end
    local _, members = finder.GuildRoster()
    if not members then return end
    local member = members[roster.Key(address)]
    if not member then
        local name, realm = address:match("^(.+)%-(.-)$")
        local current = realm and storage.Current()
        if current and current.realmVerified and Normalize(current.realm) == Normalize(realm) then
            member = members[roster.Key(name)]
        end
    end
    if member and not member.ambiguous and not member.current then return member.identity end
end

local function RecipeIDs(items)
    local ids
    local instant = C_Item and C_Item.GetItemInfoInstant
    if not instant then return end
    for _, item in ipairs(items or {}) do
        local class = select(6, instant(item.id))
        if Number(class) and class == 9 then
            ids = ids or {}
            ids[item.id] = true
        end
    end
    return ids
end

local function Capture(address)
    sending = nil
    if not Plain(address,"string") then return end
    address = address:match("^%s*(.-)%s*$")
    local now = Now()
    if address == "" or not now then return end
    local recipient, items = Recipient(address), Attachments() or draft
    local money, cod = Amount(_G.GetSendMailMoney), Amount(_G.GetSendMailCOD)
    local expires = now+(cod > 0 and 3 or 30)*DAY
    if recipient then
        if not items and money == 0 then return end
        sending = {address=address, to=recipient, message={items=items or {}, money=money, cod=cod, sent=now,
            expires=expires}}
    else
        local ids = RecipeIDs(items)
        local identity = ids and GuildRecipient(address)
        if identity then sending = {address=address, identity=identity, recipes=ids, expires=expires} end
    end
end

local function BeforeSend()
    local address = _G.SendMailNameEditBox
    if address and not (address.IsForbidden and address:IsForbidden()) then
        pcall(Capture,address:GetText())
        if prepared then
            local to, title, body = DraftFields()
            if to then CaptureRequest(to:GetText(), title:GetText(), body:GetText()) end
        end
    end
end

local function AfterSend(address, subject, body)
    pendingLetter = Letter(address, subject, body)
    if prepared then CaptureRequest(address, subject, body) end
    -- The default send button can clear its attachments before this hook.
    -- Keep its pre-click copy only when the actual recipient agrees.
    if sending and Plain(address,"string") and address:match("^%s*(.-)%s*$"):lower() == sending.address:lower() then return end
    pcall(Capture,address)
end

local function OnEvent(_, event)
    if event == "MAIL_SHOW" then
        opened = true
        HookReader()
        local button = _G.SendMailMailButton
        if button and button ~= hookedButton and button.HookScript then
            button:HookScript("PreClick",BeforeSend)
            hookedButton = button
        end
        PrepareNext()
        -- Wait for MAIL_INBOX_UPDATE before accepting an empty mailbox.
        if _G.GetInboxNumItems then
            local ok,n = pcall(_G.GetInboxNumItems)
            if ok and Number(n) and n > 0 then QueueScan() end
        end
    elseif event == "MAIL_CLOSED" then
        -- A closed mailbox can report zero for every character. Do not
        -- use that as evidence that the inbox is empty.
        opened, sending, draft, queued = nil,nil,nil,nil
        prepared, prepareToken = nil, nil
    elseif event == "MAIL_INBOX_UPDATE" then
        QueueScan()
    elseif event == "MAIL_SEND_INFO_UPDATE" then
        local ok, items = pcall(Attachments)
        draft = ok and items or nil
    else
        local letter = pendingLetter
        pendingLetter = nil
        if event == "MAIL_SEND_SUCCESS" then
            if letter then SaveLetter(letter) end
            prepared = nil
            if submitted then
                Mail.CancelCraftRequest(submitted)
                PrepareNext()
            end
        end
        submitted = nil
        local sent = event == "MAIL_SEND_SUCCESS" and sending
        sending, draft = nil,nil
        if sent and sent.identity then
            local items = guildRecipes[sent.identity] or {}
            guildRecipes[sent.identity] = items
            for id in pairs(sent.recipes) do items[id] = math.max(items[id] or 0, sent.expires) end
            guildExpiry = math.min(guildExpiry, sent.expires)
            Changed("guildRecipes")
        elseif sent then
            local record = sent.to
            record.mail = record.mail or {messages={}}
            local list = record.mail.messages
            for i=#list,1,-1 do
                if list[i].expires <= sent.message.sent then table.remove(list,i) end
            end
            list[#list+1] = sent.message
            table.sort(list,Earlier)
            inboxIndex[record.mail] = nil
            Changed(#sent.message.items > 0 and "attachments" or nil)
        end
    end
end

function Mail.Hours()
    return options and Number(options.mailWarningHours) and options.mailWarningHours or 72
end

function Mail.SetHours(hours)
    options.mailWarningHours = hours
    Changed()
end

function Mail.Remaining(seconds)
    if seconds >= DAY then return ("%dd %dh"):format(math.floor(seconds/DAY),math.floor(seconds/3600)%24) end
    if seconds >= 3600 then return ("%dh %dm"):format(math.floor(seconds/3600),math.floor(seconds/60)%60) end
    return math.ceil(seconds/60).."m"
end

function Mail.Warnings()
    local now, hours, warnings = Now(), Mail.Hours(), {}
    if not now or hours == 0 then return warnings end
    for _,entry in ipairs(storage.Characters()) do
        local mail = entry.record.mail
        for _,m in ipairs(mail and mail.messages or {}) do
            local left = m.expires-now
            if left > 0 and left <= hours*3600 then
                warnings[#warnings+1] = {entry=entry, expires=m.expires, remaining=Mail.Remaining(left), message=m}
            end
        end
    end
    table.sort(warnings,Earlier)
    return warnings
end

function Mail.Snapshot(record)
    local now, mail = Now(), record.mail
    if not now or not mail then return end
    local snapshot = {containers={},at=mail.at}
    for _,m in ipairs(mail.messages) do
        if m.expires > now then
            local label = m.sent and "Sent · unconfirmed · estimated expiry" or "Inbox · expires"
            label = label.." in "..Mail.Remaining(m.expires-now).." · "..date("%b %d %H:%M",m.expires)
            local amount = m.cod > 0 and m.cod or m.money
            if amount > 0 then
                label = label..(m.cod > 0 and " · COD " or " · ")..
                    (_G.GetCoinTextureString and _G.GetCoinTextureString(amount) or amount.."c")
            end
            snapshot.containers[#snapshot.containers+1] = {label=label, items=m.items, size=#m.items}
        end
    end
    if #snapshot.containers == 0 then snapshot.containers[1]={label="No known unexpired mail.",items={}} end
    return snapshot
end

function Mail.Init(settings)
    options = settings
    local account = storage.Account()
    account.mailedGuildRecipes = account.mailedGuildRecipes or {}
    guildRecipes = account.mailedGuildRecipes
    Prune(Now())
    local frame = CreateFrame("Frame")
    for _,event in ipairs({"MAIL_SHOW","MAIL_CLOSED","MAIL_INBOX_UPDATE","MAIL_SEND_INFO_UPDATE",
        "MAIL_SEND_SUCCESS","MAIL_FAILED"}) do
        pcall(frame.RegisterEvent,frame,event)
    end
    frame:SetScript("OnEvent",OnEvent)
    if hooksecurefunc and _G.SendMail then hooksecurefunc("SendMail",AfterSend) end
    if hooksecurefunc and _G.C_Mail and _G.C_Mail.SendMail then hooksecurefunc(_G.C_Mail,"SendMail",AfterSend) end
    C_Timer.NewTicker(60,function()
        local now = Now()
        local kind
        if now and now >= guildExpiry then
            Prune(now)
            kind = "guildRecipes"
        end
        if now and now >= inboxExpiry then
            inboxExpiry, kind = math.huge, "attachments"
        end
        Changed(kind)
    end)
end
