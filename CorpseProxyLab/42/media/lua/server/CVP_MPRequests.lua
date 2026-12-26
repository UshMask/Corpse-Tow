-- Per-session command lifecycle. No world access, network sends or clocks.
-- IDs increase within a session. Pending operations outlive the replay window.
local G=require 'CVP_LinkGraph'
local R={}
local WINDOW=64

function R.reset(peer,session,authority)
    for _,ticket in pairs(peer.pendingRequests or {}) do
        if ticket.job then authority:cancel(ticket.job) end
    end
    peer.session=session
    peer.pendingRequests={}
    peer.lastRequest=0
    peer.results={}
    peer.publishedSequence=-1
end

function R.lookup(peer,id)
    local slot=peer.results[id%WINDOW]
    if slot and slot.id==id and id>peer.lastRequest-WINDOW then return slot.answer end
    return nil,peer.pendingRequests[id]
end

local function remember(peer,id,answer)
    -- A late completion cannot evict a newer result in the same slot.
    if id>peer.lastRequest-WINDOW then
        peer.results[id%WINDOW]={id=id,answer=G.copy(answer)}
    end
end

-- Called after duplicate/pending detection. An early cancel consumes its ID
-- just like a command. Delayed packets cannot start a cancelled transfer.
function R.advance(peer,id)
    if id<=peer.lastRequest then return false end
    peer.lastRequest=id
    return true
end

function R.cancelEarly(peer,id)
    if not R.advance(peer,id) then return end
    local answer={ok=false,reason='IGUI_CVP_CancelledQueue',sequence=peer.publishedSequence}
    remember(peer,id,answer)
    return answer
end

function R.begin(peer,id)
    local ticket={id=id}
    peer.pendingRequests[id]=ticket
    return ticket
end

function R.complete(peer,ticket,answer)
    if peer.pendingRequests[ticket.id]~=ticket then return false end
    peer.pendingRequests[ticket.id]=nil
    remember(peer,ticket.id,answer)
    return true
end

return R
