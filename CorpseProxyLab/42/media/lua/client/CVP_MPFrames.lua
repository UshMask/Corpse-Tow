-- A complete snapshot is the unit of publication. Keep the first full
-- baseline until it completes, but let a fresher full snapshot repair loss.
local W=require 'CVP_LinkWire'
local F={}

function F.clear(c)
    c.assembly=nil
    c.replacement=nil
end

function F.expire(c,now)
    if c.replacement and now-c.replacement.time>5000 then c.replacement=nil end
    if c.assembly and now-c.assembly.time>5000 then
        c.assembly=c.replacement
        c.replacement=nil
    end
end

local function newPart(a,motion)
    return {motion=motion,epoch=a.epoch,sequence=a.sequence,count=a.count,revision=a.revision,
        pages={},received=0,time=getTimestampMs(),ready=a.ready,sampledAt=a.sampledAt,
        frameSchema=a.frameSchema,intervalSeconds=a.intervalSeconds}
end

-- Returns a complete validated frame, or nil and a repair flag. Never merge
-- pages across sequences, including when two observers see the same revision.
function F.push(c,a,motion)
    local first=c.assembly
    if first and first.epoch~=c.epoch and a.epoch==c.epoch then return end
    local slot='assembly'
    if first and first.epoch==a.epoch then
        if a.sequence<first.sequence then return end
        if a.sequence>first.sequence and not first.motion and first.revision==a.revision then
            if motion then return end
            slot='replacement'
        end
    end
    local part=c[slot]
    if part and part.epoch==a.epoch and a.sequence<part.sequence then return end
    if not part or part.epoch~=a.epoch or part.sequence~=a.sequence then
        if slot=='assembly' then c.replacement=nil end
        part=newPart(a,motion)
        c[slot]=part
    end
    if part.motion~=motion or part.count~=a.count or part.revision~=a.revision
        or part.ready~=a.ready or part.sampledAt~=a.sampledAt or part.frameSchema~=a.frameSchema
        or part.intervalSeconds~=a.intervalSeconds or part.pages[a.page] then return end
    part.received=part.received+1
    part.pages[a.page]=a
    if part.received~=part.count then return end
    local snapshot=W.assemble(part,motion and c.graph or nil)
    if slot=='assembly' then c.assembly=c.replacement end
    c.replacement=nil
    if not snapshot then return nil,true end
    if slot=='replacement' then c.assembly=nil end
    snapshot.motion=motion
    return snapshot
end
return F
