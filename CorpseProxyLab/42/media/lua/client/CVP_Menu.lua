-- Shared SP/MP context routing. Actions retain their existing validation/queues.
local World=require 'CVP_World'
local Feedback=require 'CVP_Feedback'
local M={}
M.types={'Base.Rope','Base.HeavyChain','Base.HeavyChain_Hook'}
M.labels={['Base.Rope']='IGUI_CVP_Rope',['Base.HeavyChain']='IGUI_CVP_Chain',['Base.HeavyChain_Hook']='IGUI_CVP_HookChain'}
function M.preference(id,values,fallback)
    local options=PZAPI and PZAPI.ModOptions and PZAPI.ModOptions:getOptions('CorpseProxyLab')
    local option=options and options:getOption(id)
    return option and values[option:getValue()] or fallback
end
function M.material(p,strict,available)
    local found,seen={},{}
    local function scan(inv)
        if seen[inv] then return end;seen[inv]=true
        local items=inv:getItems()
        for i=0,items:size()-1 do local item=items:get(i);local t=item:getFullType()
            if M.labels[t] and p:getPrimaryHandItem()~=item and p:getSecondaryHandItem()~=item then found[t]=true end
            if instanceof(item,'InventoryContainer') then scan(item:getInventory()) end
        end
    end
    if available then found=available else scan(p:getInventory()) end
    local preferred=M.preference('PreferredMaterial',M.types,p:getModData().CVPMaterial)
    if strict and M.labels[preferred] then return preferred,found end
    if found[preferred] then return preferred,found end
    for _,t in ipairs(M.types) do if found[t] then return t,found end end
    return M.labels[preferred] and preferred or 'Base.Rope',found
end
local function highlightsEnabled()
    local options=PZAPI and PZAPI.ModOptions and PZAPI.ModOptions:getOptions('CorpseProxyLab')
    local setting=options and options:getOption('ShowHighlights')
    return not setting or setting:getValue()
end
function M.sub(context,label,body)
    local opt=context:addOption(label,nil,nil)
    local sub=ISContextMenu:getNew(context)
    context:addSubMenu(opt,sub)
    if body and highlightsEnabled() then ISWorldObjectContextMenu.initWorldItemHighlightOption(opt,body) end
    return sub,opt
end
function M.lazySub(context,label,build)
    local sub,opt=M.sub(context,label)
    local built=false
    local visible,clear=sub.setVisible,sub.clear
    local function restore() sub.setVisible=visible;sub.clear=clear end
    local function populate()
        if built then return end
        build(sub);built=true;restore()
    end
    opt.onHighlightParams={}
    opt.onHighlight=function(_,_,enabled) if enabled then populate() end end
    -- Also covers opening a joypad submenu before its first highlight frame.
    if visible then sub.setVisible=function(self,value) if value then populate() end;return visible(self,value) end end
    -- Native context menus are pooled. An unopened submenu must not retain its
    -- builder when clear() returns it to vanilla or another mod.
    if clear then sub.clear=function(self,...) built=true;restore();return clear(self,...) end end
    return sub
end
function M.reason(opt,reason)
    opt.notAvailable=reason~=nil
    if reason then
        local tip=ISWorldObjectContextMenu.addToolTip()
        tip.description=reason;opt.toolTip=tip
    end
    return opt
end
function M.hint(option,text)
    if option.notAvailable then return end
    local tip=ISWorldObjectContextMenu.addToolTip()
    tip.description=text;option.toolTip=tip
end
function M.highlight(option,bodies,vehicle,ordered,endpoints)
    if not highlightsEnabled() then return end
    local rows={}
    for _,body in ipairs(bodies) do
        local row={}
        ISWorldObjectContextMenu.initWorldItemHighlightOption(row,body)
        rows[#rows+1]=row
    end
    option.onHighlightParams={}
    option.onHighlight=function(opt,menu,enabled)
        Feedback.preview(opt,menu,enabled,bodies,vehicle,ordered,endpoints)
        for _,row in ipairs(rows) do
            if row.onHighlight then row.onHighlight(row,menu,enabled,unpack(row.onHighlightParams)) end
        end
    end
end
-- A free end is rendered geometry, not an IsoObject in the context hit list.
function M.groundSquare(p,context)
    if JoypadState and JoypadState.players[p:getPlayerNum()+1] then return end
    local z=math.floor(p:getZ());local x,y
    local mouse=Viewpoint and Viewpoint.Mouse
    if mouse and mouse.worldX and mouse.worldY then
        local ok,wx,wy=pcall(function() return mouse.worldX(),mouse.worldY() end)
        if not ok then return end
        x,y=wx,wy
    end
    if x==nil and y==nil and screenToIsoX and screenToIsoY then
        local mx=getMouseX and getMouseX() or context.x
        local my=getMouseY and getMouseY() or context.y
        if mx==nil or my==nil then return end
        x=screenToIsoX(p:getPlayerNum(),mx,my,z)
        y=screenToIsoY(p:getPlayerNum(),mx,my,z)
    end
    if type(x)~='number' or type(y)~='number' or x~=x or y~=y
        or math.abs(x)>10000000 or math.abs(y)>10000000 then return end
    return getCell():getGridSquare(math.floor(x),math.floor(y),z)
end
local function viewpointEnd(mx,my,rx,ry,rz,fx,fy,fz)
    if not CVPViewpoint.active() then return false end
    if not CVPViewpoint.project(rx,ry,rz+.15) then return end
    local sx,sy=CVPViewpoint.screenX(),CVPViewpoint.screenY()
    if not CVPViewpoint.project(fx,fy,fz+.15) then return end
    local tx,ty=CVPViewpoint.screenX(),CVPViewpoint.screenY()
    return (mx-tx)^2+(my-ty)^2<(mx-sx)^2+(my-sy)^2 and 'front' or 'hitch'
end
-- Capture the chosen end when opening the menu, before walking changes position.
function M.vehiclePoint(p,car,where,clicked)
    local geometry=require 'CVP_Geometry'
    local rx,ry,rz=geometry.anchor(car,'hitch')
    local fx,fy,fz=geometry.anchor(car,'front')
    local x,y=where:getX(),where:getY()
    if clicked and not (JoypadState and JoypadState.players[p:getPlayerNum()+1]) then
        local mx,my=getMouseX(),getMouseY()
        local standard=true
        if CVPViewpoint and CVPViewpoint.active then
            local ok,point=pcall(viewpointEnd,mx,my,rx,ry,rz,fx,fy,fz)
            if ok and point then return point end
            -- A broken projection must not apply standard-camera coordinates
            -- to a different camera. Fall back to the player's nearest end.
            standard=ok and point==false
        end
        if standard and screenToIsoX and screenToIsoY then
            x=screenToIsoX(p:getPlayerNum(),mx,my,car:getZ())
            y=screenToIsoY(p:getPlayerNum(),mx,my,car:getZ())
        end
    end
    return (x-fx)^2+(y-fy)^2<(x-rx)^2+(y-ry)^2 and 'front' or 'hitch'
end
local function insideFace(face,x,y)
    local sign
    for i=1,4 do local a,b=face[i],face[i%4+1]
        local cross=(b.x-a.x)*(y-a.y)-(b.y-a.y)*(x-a.x)
        if math.abs(cross)>.001 then
            local current=cross>0
            if sign~=nil and sign~=current then return false end
            sign=current
        end
    end
    return sign~=nil
end
function M.vehicleScreenHit(car,x,y,id)
    x,y=x or getMouseX(),y or getMouseY()
    local ext=car:getScript():getExtents();local base,top={},{}
    local out=Vector3f.new()
    for i,corner in ipairs({{-1,-1},{1,-1},{1,1},{-1,1}}) do
        car:getWorldPos(corner[1]*ext:x()/2,0,corner[2]*ext:z()/2,out)
        for level,points in ipairs({base,top}) do
            local z=car:getZ()+(level-1)*ext:y()/2.44949
            local sx,sy=Feedback.projectPoint(out:x(),out:y(),z,id or 0)
            if not sx then return false end
            points[i]={x=sx,y=sy}
        end
    end
    if insideFace(top,x,y) then return true end
    for i=1,4 do local j=i%4+1
        if insideFace({base[i],base[j],top[j],top[i]},x,y) then return true end
    end
    return false
end
-- Optional APIs differ between Java and Kahlua. Isolate a missing
-- polygon method without losing screen-space or native picking.
local function polygonHit(car,x,y)
    local poly=car:getPoly()
    return poly:containsPoint(x,y)
end
local warned={}
local function tryHit(mode,fn,...)
    local ok,hit=pcall(fn,...)
    if ok then return hit==true end
    if not warned[mode] then
        warned[mode]=true
        print('[CVP picking] '..mode..' unavailable: '..tostring(hit))
    end
    return false
end
function M.vehicleName(car)
    local name=car:getScript():getName()
    return (getTextOrNull and getTextOrNull('IGUI_VehicleName'..name)) or name
end
local function viewpointMouse()
    local mouse=Viewpoint and Viewpoint.Mouse
    if not mouse or not mouse.worldX or not mouse.worldY then return end
    local okX,x=pcall(mouse.worldX);local okY,y=pcall(mouse.worldY)
    if not okX or not okY then return end
    if type(x)~='number' or type(y)~='number' or x~=x or y~=y then return end
    return x,y
end
function M.vehicleInRange(p,car)
    return car:getSquare() and math.floor(car:getZ())==math.floor(p:getZ())
        and (car:getX()-p:getX())^2+(car:getY()-p:getY())^2<=144
end
-- A native hit can be behind another model's roof. Keep that hit as a
-- candidate, but never turn an ordinary ground click into a vehicle click.
function M.pickVehicle(p,native)
    if native and not M.vehicleInRange(p,native) then return end
    local x,y=viewpointMouse()
    if not native and not x then return end
    local vehicles=getCell():getVehicles():iterator()
    local found,choices=native,nil
    local mx,my,id=getMouseX(),getMouseY(),p.getPlayerNum and p:getPlayerNum() or 0
    local seenNative=false
    while vehicles:hasNext() do local car=vehicles:next()
        if car==native then seenNative=true
        elseif M.vehicleInRange(p,car)
            and (x and tryHit('polygon',polygonHit,car,x,y) or tryHit('projection',M.vehicleScreenHit,car,mx,my,id)) then
            if found then
                choices=choices or {found}
                choices[#choices+1]=car
            else found=car end
        end
    end
    if native and not seenNative then return end
    if choices then return nil,choices end
    return found
end
function M.viewpointVehicle(p) return M.pickVehicle(p,nil) end
function M.begin(p,context,objects,focused,available)
    local v=p:getVehicle()
    local choices
    local clicked={};local any=false;local count=0
    local joypad=JoypadState and JoypadState.players[p:getPlayerNum()+1]
    if not v and joypad then
        v=ISVehicleMenu.getVehicleToInteractWith(p)
    elseif not v and IsoObjectPicker then
        local picker=IsoObjectPicker.Instance
        -- Viewpoint patches these same native entry points for its camera ray.
        -- Corpse picking applies zoom internally; vehicle picking takes scaled coordinates.
        local body=picker.PickCorpse and picker:PickCorpse(getMouseX(),getMouseY())
        if World.towable(body) then clicked[body]=true;any=true;count=1
        else v,choices=M.pickVehicle(p,picker:PickVehicle(getMouseXScaled(),getMouseYScaled())) end
    end
    if not v and not any and not choices then
        -- Explicit corpse objects are valid fallback targets; a tile is not a hit
        -- on every corpse lying on it. Ground clicks use the nearby submenu.
        for _,o in ipairs(objects) do
            if World.towable(o) and not clicked[o] then clicked[o]=true;any=true;count=count+1 end
        end
    end
    local root=context
    if choices then root=M.sub(context,getText('IGUI_CVP_ChooseVehicle'))
    elseif focused or not v and not any then root=M.sub(context,getText(focused and 'IGUI_CVP_MoreActions' or 'IGUI_CVP_TowingMenu')) end
    if Feedback.active[p] then
        local opt=root:addOption(getText('IGUI_CVP_CancelQueue'),nil,function() Feedback.cancel(p) end)
        M.hint(opt,getText('IGUI_CVP_QueueCancelHint'))
    end
    local material,available=M.material(p,false,available)
    local scope={material=material,available=available,vehicle=v,clicked=clicked,bodyClick=any,bodyCount=count,root=root,vehicles={},bodies={},active=Feedback.active[p]}
    local best=36
    scope.vehicleChoices=choices
    if not focused and not v and not any and not choices then
        local cars=getCell():getVehicles():iterator()
        while cars:hasNext() do local car=cars:next()
            local d=(car:getX()-p:getX())^2+(car:getY()-p:getY())^2
            if car:getSquare() and math.floor(car:getZ())==math.floor(p:getZ()) and d<=best then scope.primary=car;best=d end
        end
    end
    function scope:allows(b) return (not focused and not self.bodyClick) or self.clicked[b]==true end
    function scope:vehicleMenu(car)
        if self.vehicle or self.primary==car then return self.root end
        if not self.vehicles[car] then
            self.vehicles[car]=M.sub(self.root,M.vehicleName(car))
        end
        return self.vehicles[car]
    end
    function scope:bodyMenu(b,index)
        if self.bodyClick and self.bodyCount==1 then return self.root end
        if not self.bodies[b] then
            local root=self.root
            if self.vehicle then
                self.selected=self.selected or M.sub(root,getText('IGUI_CVP_SelectedBodyMenu'))
                root=self.selected
            end
            self.bodies[b]=M.sub(root,getText('IGUI_CVP_BodyMenu',tostring(index)),b)
        end
        return self.bodies[b]
    end
    return scope
end
return M
