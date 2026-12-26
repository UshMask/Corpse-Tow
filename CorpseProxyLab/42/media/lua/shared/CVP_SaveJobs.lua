-- One authority transaction at a time. Only immutable native save snapshots leave the game thread.
local Jobs={}
local active
-- A position checkpoint may finish after cancellation. Acknowledge its
-- revision first, then decline any subsequent inventory/topology change.
function Jobs.cancellation()
    if active and active.thread==coroutine.running() and not active.committed then
        return active.cancelled
    end
end
function Jobs.beforeIntent(check)
    if active and active.thread==coroutine.running() and not active.committed then
        active.checkIntent=check
    end
end
function Jobs.call(name,...)
    local checkpoint=name=='writePositions'
    if checkpoint then name='write' end
    local native=CVPEquipmentPersistence
    if not active or coroutine.running()~=active.thread then
        -- Java exposure can log an exception and return nil despite a successful
        -- pcall. The write envelope classifies the outcome explicitly, so nil is
        -- never confused with a confirmed durable write.
        if name=='write' and type(native.writeEnvelope)=='function' then
            local checked,envelope=pcall(native.writeEnvelope,...)
            if not checked then return false,tostring(envelope) end
            if type(envelope)~='table' then return false,'equipment backend returned an invalid write envelope' end
            if envelope.status=='confirmed' then return true,true end
            return false,tostring(envelope.reason or 'equipment write not confirmed')
        end
        return pcall(native[name],...)
    end
    if name=='write' and not checkpoint and not active.committed then
        local why=active.cancelled or (active.valid and active.valid())
            or (active.checkIntent and active.checkIntent())
        if why then return false,why end
    end
    local fn=native[name..'Async'];if not fn then return false,'asynchronous persistence unavailable' end
    local ok,ticket=pcall(fn,...);if not ok then return false,tostring(ticket) end
    -- Java exposure can log an exception and return nil despite a successful pcall.
    if ticket==nil then return false,'equipment backend unavailable' end
    if name=='write' and not checkpoint then active.committed=true;active.checkIntent=nil end
    while true do
        local checked,state=pcall(native.poll,ticket)
        if not checked then return false,tostring(state) end
        if state~=0 and state~=1 then return false,'equipment checkpoint not acknowledged' end
        if state==1 then
            if not checkpoint and active.cancelled and not active.committed then return false,active.cancelled end
            local done,result=pcall(native.result,ticket)
            if not done then return false,tostring(result) end
            if result==nil then return false,'equipment checkpoint not acknowledged' end
            if name=='write' and result~=true then return false,'equipment write not confirmed' end
            return true,result
        end
        -- Yield OUTSIDE pcall: Kahlua cannot suspend a protected call.
        coroutine.yield()
    end
end
function Jobs.new(run,callback,valid)
    local job={callback=callback,valid=valid}
    job.thread=coroutine.create(run);return job
end
function Jobs.advance(job)
    if job.done then return true end
    if not job.committed and job.valid then
        local why=job.valid()
        if why then
            if not job.started then job.done=true;job.callback(false,nil,why);return true end
            job.cancelled=why
        end
    end
    job.started=true;active=job
    local resumed,ok,value,reason=coroutine.resume(job.thread)
    active=nil
    if not resumed or coroutine.status(job.thread)=='dead' then
        job.done=true
        if not resumed then job.callback(false,nil,tostring(ok)) else job.callback(ok,value,reason) end
    end
    return job.done==true
end
return Jobs
