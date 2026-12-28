"""Right-click routing through the shipped SP and MP event handlers, in memory."""
from itertools import product
import unittest

from test_link_client import client
from test_link_multiplayer import Network


MODES = tuple(product(('SP', 'MP'), ('on', 'off', 'absent')))
BODY_LINKS = 'root=link(C,A,rope); tail=link(A,B,chain)'
GROUND_ENDS = """
    root=link(C,A,rope); tail=link(C,B,chain)
    for _,id in ipairs({root,tail}) do
        local row=S.graph.links[id]
        beside(row.b)
        assert(R:command(player,{op='release',id=id,side='b',revision=row.revision}))
    end
"""


def scene(mode, camera, setup):
    # Network only transfers tables between Lua VMs. No sockets or game processes.
    net = Network() if mode == 'MP' else None
    lua = net.clients['owner'] if net else client()
    (net.server if net else lua).execute(setup)
    if net:
        net.publish()
    lua.execute("""
        local camera=...
        function getMouseX() return 100 end
        function getMouseY() return 150 end
        function getMouseXScaled() return 200 end
        function getMouseYScaled() return 300 end
        local picker=IsoObjectPicker.Instance
        picker.PickCorpse=function(_,x,y)
            assert(x==100 and y==150)
            return nativeBody
        end
        picker.PickVehicle=function(_,x,y)
            assert(x==200 and y==300)
            vehicleCalls=vehicleCalls+1
            return nativeCar
        end

        -- The camera bridge and the mouse ray are independent optional APIs.
        -- A distant projection misses the cursor unless the case requests a roof.
        if camera=='absent' then
            CVPViewpoint=nil
            Viewpoint=nil
        else
            local sx,sy
            CVPViewpoint.active=function() return camera=='on' end
            CVPViewpoint.project=function(x,y,z)
                sx=(roof and 100 or 400)+x
                sy=150+y-z
                return true
            end
            CVPViewpoint.screenX=function() return sx end
            CVPViewpoint.screenY=function() return sy end
            Viewpoint={Mouse={worldX=function() return nil end, worldY=function() return nil end}}
        end
        car.getScript=function() return {
            getName=function() return 'TestCar' end,
            getExtents=function() return {
                x=function() return 2 end, y=function() return 2.44949 end, z=function() return 4 end
            } end
        } end
        car.getWorldPos=function(_,x,y,z,out)
            out.xx=x; out.yy=z; out.z=function() return 0 end
        end

        function clickWorld(objects)
            options={}; context.children={}; vehicleCalls=0
            callbacks.OnFillWorldObjectContextMenu(0,context,objects,false)
        end
        function has(key)
            for _,opt in ipairs(options) do
                if opt.label==getText('IGUI_CVP_'..key) then return true end
            end
            return false
        end
        function tile(square)
            return {kind='IsoObject',getSquare=function() return square end}
        end
    """, camera)
    return lua, net


def finish(lua, net):
    if net:
        net.finish()
        net.publish()
    else:
        lua.execute('completeJob()')


class CursorRoutingTests(unittest.TestCase):
    def test_native_corpse_beats_vehicle_and_competing_explicit_body(self):
        for mode, camera in MODES:
            with self.subTest(mode=mode, camera=camera):
                lua, net = scene(mode, camera, BODY_LINKS)
                lua.execute("""
                    nativeBody=body2; nativeCar=car; roof=true
                    clickWorld({body})
                    assert(vehicleCalls==0 and has('DetachBody') and not has('DetachBodyMiddle'))
                    choose('IGUI_CVP_DetachBody')
                """)
                finish(lua, net)
                (net.server if net else lua).execute("""
                    assert(S.graph.links[root].b.key=='A')
                    assert(S.graph.links[tail].a.key=='A' and S.graph.links[tail].b.kind=='ground')
                """)

    def test_explicit_corpse_fallback_and_floor_on_same_square(self):
        for mode, camera in MODES:
            with self.subTest(mode=mode, camera=camera):
                lua, net = scene(mode, camera, BODY_LINKS)
                lua.execute("""
                    local floor=tile(body:getSquare())
                    clickWorld({floor})
                    assert(#options==0 and #context.children==0)
                    clickWorld({body,floor,body})
                    assert(vehicleCalls==1 and has('DetachBodyMiddle') and not has('DetachBody'))
                    IsoObjectPicker.Instance.PickCorpse=nil
                    clickWorld({floor,body2})
                    assert(has('DetachBody') and not has('DetachBodyMiddle'))
                    IsoObjectPicker=nil
                    clickWorld({body})
                    choose('IGUI_CVP_DetachBodyMiddle')
                """)
                finish(lua, net)
                (net.server if net else lua).execute("""
                    assert(S.graph.links[root].b.kind=='joint' and S.graph.links[tail].a.kind=='joint')
                    assert(S.graph.links[tail].b.key=='B')
                """)

    def test_projected_roof_requires_active_bridge(self):
        for mode, camera in MODES:
            with self.subTest(mode=mode, camera=camera):
                lua, _ = scene(mode, camera, BODY_LINKS)
                lua.execute("""
                    local active=...
                    roof=true; clickWorld({body})
                    assert(has('DetachFromCar')==active and has('DetachBodyMiddle')~=active)
                    nativeCar=car; clickWorld({body})
                    assert(has('DetachFromCar') and not has('DetachBodyMiddle'))
                """, camera == 'on')

    def test_disappearing_native_body_does_not_redirect_to_another_target(self):
        for mode, camera in MODES:
            with self.subTest(mode=mode, camera=camera):
                lua, _ = scene(mode, camera, BODY_LINKS)
                lua.execute("""
                    nativeBody=body2; nativeCar=car; body2.world=false
                    clickWorld({body})
                    assert(#options==0 and vehicleCalls==0)
                    -- A fake-dead object does not qualify as a native corpse hit.
                    body2.world=true; body2.isFakeDead=function() return true end
                    nativeCar=nil; clickWorld({body})
                    assert(has('DetachBodyMiddle') and not has('DetachBody'))
                """)

    def test_ground_ray_iso_and_object_square_pick_one_specific_end(self):
        for mode, camera in MODES:
            with self.subTest(mode=mode, camera=camera):
                lua, net = scene(mode, camera, GROUND_ENDS)
                lua.execute("""
                    local graph=isClient() and CVPMPClient.graph or S.graph
                    local ends={}
                    for _,link in pairs(graph.links) do ends[link.material]=link.b end
                    local r,c=ends['Base.Rope'],ends['Base.HeavyChain']
                    local function square(e) return gridSquare(math.floor(e.x),math.floor(e.y),0) end
                    assert(square(r)~=square(c))
                    local onRope,onChain=tile(square(r)),tile(square(c))
                    local reads=0
                    screenToIsoX=function(i,x,y,z)
                        assert(i==0 and x==100 and y==150 and z==0)
                        reads=reads+1; return r.x
                    end
                    screenToIsoY=function() return r.y end
                    -- Missing or empty ray: the isometric hit wins over the object list.
                    clickWorld({onChain})
                    assert(reads==1 and has('LinkTakeRope') and not has('LinkTakeChain'))
                    clickWorld({})
                    assert(reads==2 and has('LinkTakeRope') and not has('LinkTakeChain'))
                    -- Neither a camera nor a projection is required for an explicit square.
                    local iso=screenToIsoX
                    screenToIsoX=nil
                    clickWorld({onChain})
                    assert(has('LinkTakeChain') and not has('LinkTakeRope'))
                    clickWorld({})
                    assert(#options==0)
                    screenToIsoX=iso
                    -- A bad ray may fall back to the object, never to the wrong camera.
                    Viewpoint={Mouse={worldX=function() return c.x end,worldY=function() return nil end}}
                    for _,bad in ipairs({function() return nil end, function() return 0/0 end,
                                         function() error('ray unavailable') end}) do
                        Viewpoint.Mouse.worldY=bad
                        clickWorld({onChain})
                        assert(has('LinkTakeChain') and not has('LinkTakeRope') and reads==2)
                    end
                    -- A live mouse API can outlast the projection bridge.
                    Viewpoint.Mouse.worldY=function() return c.y end
                    clickWorld({onRope})
                    assert(reads==2 and has('LinkTakeChain') and not has('LinkTakeRope'))
                    choose('IGUI_CVP_LinkTakeChain')
                """)
                finish(lua, net)
                (net.server if net else lua).execute("""
                    assert(S.graph.links[root].b.kind=='ground')
                    local endRef=S.graph.links[tail].b
                    assert(endRef.kind=='held' and endRef.holder==player:getUsername())
                """)


if __name__ == '__main__':
    unittest.main()
