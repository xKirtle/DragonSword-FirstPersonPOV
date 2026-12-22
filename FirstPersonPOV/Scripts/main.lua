-- DragonSword: Awakening | UE4SS 4.0
-- Extend wheel and controller zoom into first person. Configure head follow in settings.txt.
local VERSION = "0.1.0"
local Config = {
    FirstPersonFOV = 110,             -- horizontal degrees, or 0 for game FOV
    ThirdPersonFOV = 0,               -- follow the game, or enter degrees (e.g. 85)
    StaminaHUD = true,     -- keep the native stamina gauge in view
    StaminaX = -210,       -- UI units left (-) or right (+) of center
    StaminaScale = 1.5,    -- native gauge scale in first person
    EyeUp = 5,             -- cm above the animated head bone
    EyeForward = 7,        -- minimum cm toward the viewing direction
    AutoEyeClearance = true, -- estimate space for hair and headgear from the rig
    LookDown = 85,         -- 5 degrees short of looking straight down
    NeckClearance = 4,     -- extra cm forward at the lowest pitch, 0 to disable
    IdleSway = 10,          -- percent of horizontal sway and rotation while standing
    HeadFollow = true,    -- add animated head turns to mouse look
    MovementFollow = 0,    -- percent of normal movement sway and rotation on foot
    YawReference = "Actor", -- horizontal view limit during actions
    AnimationYawLimit = 80, -- degrees either side during on-foot actions, 0 disables
    CombatFollow = 0,      -- percent of normal follow during attacks and dodges
    FollowStrength = 40,   -- percent of animated yaw, pitch and roll, 0 to 100
    Strafe = true,         -- face mouse yaw during walking and sprinting
    ForwardOnlySprint = true, -- allow W, W+A, W+D on foot in first person
    BlockBackwardSprintDodge = true, -- walking backwards remains available on foot
    TurnWhileIdle = true,  -- first person on foot only, independent of head follow
    IdleTurnSpeed = 900,   -- max degrees per second to catch up with mouse yaw
    FollowSmoothing = 0.06, -- seconds, 0 for immediate animation offsets
    Stabilize = 0.045,     -- smooth head position only, seconds (0 = raw)
    ReduceFade = true,     -- keep the local body and weapons visible up close
    ReverseWheel = false,   -- true if wheel down is your game's zoom-in direction
    LogZoom = false,        -- optional zoom and camera diagnostics
}

local UE = require("UEHelpers")
local function log(s) print("[FirstPersonPOV] " .. s .. "\n") end
-- Only parse the settings file beside this mod's enabled.txt. Never
-- execute configuration as Lua or look in other installations.
local function readSettings()
    local src=debug.getinfo(1,"S").source
    local dir=src:match("^@(.+)[/\\]Scripts[/\\]main%.lua$")
    if not dir then return end
    local file=io.open(dir.."/settings.txt","r")
    if not file then log("settings.txt missing, using built-in defaults") return end
    for line in file:lines() do
        line=line:gsub("^\239\187\191",""):gsub("[#;].*$","")
        local key,input=line:match("^%s*([%w_]+)%s*=%s*(%S+)%s*$")
        if key and Config[key]~=nil then
            local value
            if key=="YawReference" then
                value=({actor="Actor",spine="Spine",pelvis="Pelvis"})[input:lower()]
            elseif type(Config[key])=="boolean" then
                if input:lower()=="true" then value=true elseif input:lower()=="false" then value=false end
            else
                value=tonumber(input)
                if value and math.abs(value)>100000 then value=nil end
            end
            if value~=nil then Config[key]=value else log("Invalid setting: "..key) end
        elseif line:find("%S") then log("Unrecognized settings.txt entry: "..line:sub(1,40)) end
    end
    file:close()
    Config.StaminaScale=math.max(0.5,math.min(2.5,Config.StaminaScale))
    Config.StaminaX=math.max(-700,math.min(700,Config.StaminaX))
    if Config.LogZoom then
        log(("settings.txt loaded, first FOV %g, third FOV %g (0 = game)"):format(
            Config.FirstPersonFOV,Config.ThirdPersonFOV))
    end
end
local settingsOK,settingsError=pcall(readSettings)
if not settingsOK then log("Settings error: "..tostring(settingsError)) end

local function valid(o) return o and o:IsValid() end
-- A team replacement can leave a retiring pawn visible to UE4SS for
-- several seconds after Unreal stops accepting component attachments.
local function liveActor(o) return valid(o) and not o.bActorIsBeingDestroyed end
local function id(o) return valid(o) and o:GetAddress() or 0 end

-- Read the local player through the viewport instead of searching all actors every frame.
local function controller()
    local viewport = UE.GetGameViewportClient()
    local game = valid(viewport) and viewport.GameInstance
    if not valid(game) then game = UE.GetGameInstance() end
    local players = valid(game) and game.LocalPlayers
    if players and players:GetArrayNum() > 0 then
        local player = players[1]
        if valid(player) then return player.PlayerController end
    end
end

-- EngineTick pre sees the last completed player input frame. Read both kinds
-- of Unreal wheel input, counting a matching axis and button as one gesture.
local axis, up, down
local function wheel(pc)
    if not axis then
        axis = {KeyName=FName("MouseWheelAxis")}
        up = {KeyName=FName("MouseScrollUp")}
        down = {KeyName=FName("MouseScrollDown")}
    end
    local amount = pc:GetInputAnalogKeyState(axis)
    if math.abs(amount) < 0.001 then
        if pc:WasInputKeyJustPressed(down) then amount = -1
        elseif pc:WasInputKeyJustPressed(up) then amount = 1
        else return 0 end
    end
    return Config.ReverseWheel and -amount or amount
end

local function class(o)
    return valid(o) and o:GetClass():GetFName():ToString() or ""
end
local function mounted(p)
    if not valid(p) then return false end
    local name = class(p.CharacterMovement)
    return name == "DVehicleMovementComponent" or name == "DsVehicleMovementComponent"
end

-- Keep the user's choice independent of the current camera. Switching,
-- mounting and temporary skill cameras may all replace it for several frames.
local active, wanted, previous, owner, lastPawn
local slot = "FirstPersonPOV.restore.v2"
local function remember(s)
    local f = {s.pc,s.pawn,s.person,s.cam,s.parent,s.socket,s.control and 1 or 0,
        s.loc.X,s.loc.Y,s.loc.Z,s.rot.Pitch,s.rot.Yaw,s.rot.Roll,s.mgr,s.mounted and 1 or 0}
    for addr,changes in pairs(s.saved) do
        for key,value in pairs(changes) do
            f[#f+1],f[#f+2],f[#f+3] = addr,key,value
        end
    end
    ModRef:SetSharedVariable(slot, table.concat(f,"|"))
end
local function recover()
    local raw = ModRef:GetSharedVariable(slot)
    if not raw or raw == "" then return end
    local a = {}
    for value in raw:gmatch("[^|]+") do a[#a+1] = tonumber(value) or value end
    active = {pc=a[1],pawn=a[2],person=a[3],cam=a[4],parent=a[5],socket=tostring(a[6]),
        control=a[7]==1,loc={X=a[8],Y=a[9],Z=a[10]},rot={Pitch=a[11],Yaw=a[12],Roll=a[13]},
        mgr=a[14],mounted=a[15]==1,saved={}}
    for i=16,#a,3 do
        local addr = a[i]
        active.saved[addr] = active.saved[addr] or {}
        active.saved[addr][a[i+1]] = a[i+2]
    end
end

-- Record only fields we change. Look up live objects again when restoring.
local function save(s, obj, key, value)
    local a = id(obj)
    local row = s.saved[a] or {}
    s.saved[a] = row
    if row[key] == nil then row[key],s.dirty = value,true end
end
local function saveChanges(s)
    if s.dirty then remember(s) s.dirty=false end
end
local minPitch = -math.min(89,math.max(0,Config.LookDown))
local function pitch(s, pc, undo, floor)
    local function limit(obj)
        local old = s.saved[id(obj)]
        local value = floor or minPitch
        if undo then
            -- A reload has only the saved original, not the last animated limit.
            if old and old.pitch and ((old.dynamic and not s.frames)
                or math.abs(obj.ViewPitchMin-(s.lastFloor or old.limit))<0.001) then
                obj.ViewPitchMin = old.pitch
            end
        elseif obj.ViewPitchMin and math.abs(obj.ViewPitchMin-value)>0.001 then
            save(s,obj,"pitch",obj.ViewPitchMin)
            save(s,obj,"limit",value)
            if floor then save(s,obj,"dynamic",1) end
            obj.ViewPitchMin = value
        end
    end
    if not valid(pc) then return end
    limit(pc)
    if id(pc.PlayerCameraManager)==s.mgr then limit(pc.PlayerCameraManager) end
    s.lastFloor = floor or minPitch
end

-- These switches belong to DragonSword's camera-distance material mask.
-- Only change live dynamic instances on the local body and its own weapons.
local switches = { UseMaskedCamera_Depth=0, UseMaskedCamera_Angle=0, OpacityMinValue=1 }
local function material(s, mat, undo)
    if class(mat) ~= "MaterialInstanceDynamic" then return end
    local row = s.saved[id(mat)]
    if undo and not row then return end
    for key,desired in pairs(switches) do
        local name = FName(key)
        local value = mat:K2_GetScalarParameterValue(name)
        if undo then
            if row[key] and value == desired then mat:SetScalarParameterValue(name,row[key]) end
        elseif value ~= desired and (key ~= "OpacityMinValue"
            or mat:K2_GetScalarParameterValue(FName("OpactyMaskDistance")) > 0) then
            -- "Opacty" is the spelling used by the game.
            save(s,mat,key,value)
            mat:SetScalarParameterValue(name,desired)
        end
    end
end
local function materials(s, person, undo)
    if not Config.ReduceFade and not undo then return end
    local function visit(mesh)
        if not valid(mesh) then return end
        for i=0,mesh:GetNumMaterials()-1 do material(s,mesh:GetMaterial(i),undo) end
    end
    visit(person.Mesh)
    if person.CharacterWeaponMap then
        person.CharacterWeaponMap:ForEach(function(_,v)
            local w = v:get()
            if valid(w) then visit(w.SkeletalMeshComponent) end
        end)
    end
end

-- UE4SS exposes these packed Unreal flags as booleans. Store numeric
-- originals so the same undo record survives a Lua reload.
local function flag(s,obj,key,target,setter)
    if not valid(obj) then return end
    local row = s.saved[id(obj)]
    local old = row and row[key]
    if target == nil and old == nil then return end
    local current = obj[key]
    if type(current) ~= "boolean" then return end
    local restore = target == nil
    if restore then target = old == 1 end
    if current ~= target then
        if not restore then save(s,obj,key,current and 1 or 0) end
        if setter then setter(obj,target) else obj[key] = target end
    end
    if restore then row[key],s.dirty = nil,true end
end

local function cast(m,v) m:SetCastShadow(v) end
local function castHidden(m,v) m:SetCastHiddenShadow(v) end
local function hideFromOwner(m,v) m:SetOwnerNoSee(v) end
local function headAccessory(name)
    for token in name:gmatch("[%a]+") do
        if token=="crown" or token=="tiara" or token=="helmet" or token=="hat"
            or token=="headgear" or token=="headdress" then return true end
    end
    return false
end
local function headAsset(person)
    local path = person.MeshHeadAssetPath
    return path and path.AssetPath.AssetName:ToString():lower()
end
-- Costumes sometimes use opaque asset names. DragonSword's render parts
-- map labels the head explicitly (DENM_RenderParts.Head = 1).
local function renderHead(person)
    local render = person.CharacterRenderComponent
    if not valid(render) then return end
    local found
    render.MIDCharacterMap:ForEach(function(k,v)
        if k:get() == 1 then found = id(v:get().SkeletalMeshComponent) end
    end)
    return found
end
local function headParts(s,person,undo)
    -- Separate heads may follow the body's skeleton. Scaling the leader's
    -- head to zero would also erase those meshes from the shadow pass.
    local body = person.Mesh
    local parts = person:K2_GetComponentsByClass(StaticFindObject("/Script/Engine.SkeletalMeshComponent"))
    local ok,expected = pcall(headAsset,person)
    local mapped,headID = pcall(renderHead,person)
    local split = false
    for _,ref in ipairs(parts) do
        local m = ref:get()
        if valid(m) and id(m) ~= id(body) then
            local row = s.saved[id(m)]
            local ours = row and row.part
            local isHead,accessory
            if not undo and (ours or not m.bHiddenInGame) then
                local asset = m:GetSkeletalMeshAsset()
                local name = valid(asset) and asset:GetFName():ToString():lower() or ""
                isHead = (mapped and headID == id(m)) or (name ~= "" and
                    ((ok and name == expected) or name:find("_head") or name:find("_face")))
                accessory = name:find("_hair") or headAccessory(name)
            end
            if isHead or accessory then
                if isHead then split = true end
                save(s,m,"part",1)
                if not m.bHiddenInGame then m:SetHiddenInGame(true,false) end
                flag(s,m,"CastShadow",true,cast)
                flag(s,m,"bCastHiddenShadow",true,castHidden)
                -- The game can unhide parts mid-animation between refreshes.
                flag(s,m,"bOwnerNoSee",true,hideFromOwner)
            elseif ours then
                flag(s,m,"bOwnerNoSee",nil,hideFromOwner)
                flag(s,m,"bCastHiddenShadow",nil,castHidden)
                flag(s,m,"CastShadow",nil,cast)
                if m.bHiddenInGame then m:SetHiddenInGame(false,false) end
                row.part,s.dirty = nil,true
            end
        end
    end
    if not undo and s.split ~= split then
        s.split = split
        if Config.LogZoom then
            log(split and "Head shadow enabled on separate mesh" or "No separate head found, using bone hiding")
        end
    end
end

local warnings = {}
local function optional(label, fn, ...)
    local ok, err = pcall(fn,...)
    if not ok and not warnings[label] then
        warnings[label] = true
        log(label .. ": " .. tostring(err))
    end
end
local function appearance(s, person, undo)
    if not valid(person) then return end
    optional("head parts",headParts,s,person,undo)
    local mesh = person.Mesh
    if valid(mesh) then
        local head = FName("head")
        local row = s.saved[id(mesh)]
        if undo or s.split then
            if row and row.bone then
                mesh:UnHideBoneByName(head)
                row.bone,s.dirty = nil,true
            end
        elseif mesh:GetBoneIndex(head) >= 0 and not mesh:IsBoneHiddenByName(head) then
            save(s,mesh,"bone",1)
            mesh:HideBoneByName(head,0) -- PBO_None, leave physics bodies alone
        end
    end
    optional("near-camera fade",materials,s,person,undo)
end

local function tryAttach(child,parent,socket)
    if not valid(child) or not valid(parent) or child:IsBeingDestroyed()
        or parent:IsBeingDestroyed() then return false end
    -- KeepRelative for all three transform rules. Never weld physics bodies.
    child:K2_AttachToComponent(parent,FName(socket),0,0,0,false)
    return valid(parent) and id(child.AttachParent)==id(parent)
end
local function attach(child,parent,socket)
    local ok,attached=pcall(tryAttach,child,parent,socket)
    if not ok and not warnings.attach then
        warnings.attach=true
        log("Attachment unavailable: "..tostring(attached))
    end
    return ok and attached
end
local function pose(cam, loc, rot)
    cam:K2_SetRelativeLocationAndRotation(loc, rot, false, {}, true)
end
local function findById(current, wanted, class)
    if id(current) == wanted then return current end
    for _,obj in ipairs(FindAllOf(class) or {}) do
        if id(obj) == wanted then return obj end
    end
end

-- DragonSword uses the same component on the rider for both stamina pools.
-- Its UMG tick computes an X offset from zoom. Keep its anchor on the
-- camera axis and make that calculation constant. Leave progress, swim,
-- warnings, colors and the game's own show/hide rules alone.
local hudType = "DVehicleInfoWidgetComponent"
local function localGauge(person,pc)
    local cls = StaticFindObject("/Script/DSClient." .. hudType)
    if valid(cls) then
        local c = person:GetComponentByClass(cls)
        if valid(c) then return c end
    end
    for _,c in ipairs(FindAllOf(hudType) or {}) do
        if valid(c) then
            local w = c.VehicleInfoWidget
            if id(c.PlayerCharacter)==id(person) or (valid(w) and id(w.TargetPlayerController)==id(pc)
                and id(w.WidgetOwner)==id(person)) then return c end
        end
    end
end
local gaugeSettings = {GaugeDistance=0,AddGaugePos=Config.StaminaX,
    MinScale=Config.StaminaScale,MaxScale=Config.StaminaScale}
local function pinGauge(s,person,pc,cam)
    if not Config.StaminaHUD then return end
    local c = localGauge(person,pc)
    if not valid(c) or not valid(c.AttachParent) then
        if s.frames==60 and Config.LogZoom then log("Waiting for rider stamina component") end
        return
    end
    local w = c.VehicleInfoWidget
    if not valid(w) then w = c:GetUserWidgetObject() end
    if not valid(w) or (valid(w.TargetPlayerController) and id(w.TargetPlayerController)~=s.pc) then return end
    local parent = id(c.AttachParent)
    local loc = c.RelativeLocation
    if parent ~= s.cam then
        save(s,c,"hudParent",parent)
        save(s,c,"hudSocket","@"..c.AttachSocketName:ToString())
        save(s,c,"hx",loc.X)
        save(s,c,"hy",loc.Y)
        save(s,c,"hz",loc.Z)
        save(s,c,"hudSpace",c:GetWidgetSpace())
        save(s,c,"hudAbsolute",c.bAbsoluteLocation and 1 or 0)
        saveChanges(s)
        if not attach(c,cam,"None") then return end
        if c:GetWidgetSpace() ~= 1 then c:SetWidgetSpace(1) end
        if c.bAbsoluteLocation then c:SetAbsolute(false,c.bAbsoluteRotation,c.bAbsoluteScale) end
    elseif not (s.saved[id(c)] and s.saved[id(c)].hudParent) then
        return
    end
    if parent ~= s.cam or loc.X ~= 200 or loc.Y ~= 0 or loc.Z ~= 0 then
        c:K2_SetRelativeLocation({X=200,Y=0,Z=0},false,{},true)
    end
    for key,value in pairs(gaugeSettings) do
        if type(w[key])=="number" and math.abs(w[key]-value)>0.0001 then
            save(s,w,"hudComponent",id(c))
            save(s,w,key,w[key])
            w[key]=value
        end
    end
    if Config.LogZoom and not s.hudLogged then
        log(("Pinned native stamina (X %g, scale %g)"):format(Config.StaminaX,Config.StaminaScale))
        s.hudLogged = true
    end
end
local function releaseGauge(s,person)
    local current
    if valid(person) then
        local cls = StaticFindObject("/Script/DSClient." .. hudType)
        if valid(cls) then current=person:GetComponentByClass(cls) end
    end
    for addr,row in pairs(s.saved) do
        if row.hudParent then
            local c = findById(current,addr,hudType)
            if valid(c) then
                if id(c.AttachParent)==s.cam then
                    local parent = valid(person) and person.CapsuleComponent
                    if id(parent)~=row.hudParent and valid(person) then parent=person.Mesh end
                    parent=findById(parent,row.hudParent,"SceneComponent")
                    if valid(parent) then attach(c,parent,row.hudSocket:sub(2)) end
                end
                if row.hudAbsolute==1 then c:SetAbsolute(true,c.bAbsoluteRotation,c.bAbsoluteScale) end
                if id(c.AttachParent)==row.hudParent then
                    c:K2_SetRelativeLocation({X=row.hx,Y=row.hy,Z=row.hz},false,{},true)
                end
                if c:GetWidgetSpace()~=row.hudSpace then c:SetWidgetSpace(row.hudSpace) end
            end
        elseif row.hudComponent then
            local c = findById(current,row.hudComponent,hudType)
            local w = findById(valid(c) and c.VehicleInfoWidget,addr,"DVehicleInfoWidget")
            if valid(w) then
                for key in pairs(gaugeSettings) do if row[key] then w[key]=row[key] end end
            end
        end
    end
end

-- DragonSword rewrites the component FOV after the Lua tick. The local
-- controller's FOV command sets the camera manager's final angle instead.
-- Zero releases the override so the normal zoom and action FOV can vary.
local function degrees(value)
    if type(value)=="number" and value>0 then return math.max(30,math.min(120,value)) end
end
local firstFOV,thirdFOV = degrees(Config.FirstPersonFOV),degrees(Config.ThirdPersonFOV)
local fovSlot = "FirstPersonPOV.fov.v2"
local fovPC,fovManager,previousFOV,appliedFOV,measureAfter

local function recoverFOV()
    local raw = ModRef:GetSharedVariable(fovSlot)
    if raw and raw~="" then
        local a,b,c,d=raw:match("^([^|]+)|([^|]+)|([^|]+)|([^|]+)$")
        fovPC,fovManager,previousFOV,appliedFOV=tonumber(a),tonumber(b),tonumber(c),tonumber(d)
    end
    -- Clean up a component override left by a live reload from an earlier build.
    local legacy="FirstPersonPOV.fov.v1"
    raw=ModRef:GetSharedVariable(legacy)
    if not raw or raw=="" then return end
    local a,b,c=raw:match("^([^|]+)|([^|]+)|([^|]+)$")
    local cam=findById(nil,tonumber(a),"DsCameraComponent")
    if valid(cam) and math.abs(cam.FieldOfView-tonumber(c))<0.001 then
        cam:SetFieldOfView(tonumber(b))
    end
    ModRef:SetSharedVariable(legacy,"")
end

-- Also check the projection if the viewport exposes it. The component
-- and cached POV can both differ from the final horizontal viewing angle.
local function projectionFOV(pc)
    local layout=StaticFindObject("/Script/UMG.Default__WidgetLayoutLibrary")
    if not valid(layout) then return end
    local size=layout:GetViewportSize(pc)
    if size.X<=0 or size.Y<=0 then return end
    local a,b={},{}
    if not pc:DeprojectScreenPositionToWorld(0,size.Y/2,{},a)
        or not pc:DeprojectScreenPositionToWorld(size.X,size.Y/2,{},b) then return end
    return math.deg(math.acos(math.max(-1,math.min(1,a.X*b.X+a.Y*b.Y+a.Z*b.Z))))
end
local function fieldOfView(pc,target)
    local mgr=valid(pc) and pc.PlayerCameraManager
    if not valid(mgr) then target=nil end
    if fovPC and (not target or id(pc)~=fovPC or id(mgr)~=fovManager) then
        local old=findById(pc,fovPC,"DsPlayerController")
        if valid(old) and id(old.PlayerCameraManager)==fovManager
            and math.abs(old.PlayerCameraManager:GetFOVAngle()-appliedFOV)<0.001 then
            old:FOV(previousFOV)
        end
        fovPC,fovManager,previousFOV,appliedFOV,measureAfter=nil,nil,nil,nil,nil
        ModRef:SetSharedVariable(fovSlot,"")
    end
    if not target then return end
    local actual=mgr:GetFOVAngle()
    local changed=appliedFOV~=target
    if changed then
        if not fovPC then
            -- Preserve a detectable pre-existing camera manager override.
            local cache=mgr.CameraCachePrivate
            local native=cache and cache.POV and cache.POV.FOV
            previousFOV=(native and native>0 and math.abs(native-actual)>0.001) and actual or 0
            fovPC,fovManager=id(pc),id(mgr)
        end
        appliedFOV,measureAfter=target,20
        ModRef:SetSharedVariable(fovSlot,table.concat({fovPC,fovManager,previousFOV,target},"|"))
    end
    if changed or math.abs(actual-target)>0.001 then pc:FOV(target) end
    if Config.LogZoom and measureAfter>0 then
        measureAfter=measureAfter-1
        if measureAfter==0 then
            local ok,angle=pcall(projectionFOV,pc)
            local extra=ok and angle and (", horizontal projection %.1f"):format(angle) or ""
            log(("FOV request %.1f, camera manager %.1f"):format(target,mgr:GetFOVAngle())..extra)
        end
    end
end

-- DragonSword can restore its walking yaw rate during a direction change.
-- Zero only the yaw channel during ordinary locomotion. Never touch speed,
-- acceleration, the attack rotation or the player's control direction.
local function walkYaw(s,move,key,hold)
    if not valid(move) then return end
    local row = s.saved[id(move)]
    if not hold and not (row and row[key]) then return end
    local rot = move[key]
    if not rot or type(rot.Yaw) ~= "number" then return end
    if hold then
        if rot.Yaw ~= 0 then
            save(s,move,key,rot.Yaw)
            rot.Yaw=0
        end
    else
        if rot.Yaw == 0 then rot.Yaw=row[key] end
        row[key],s.dirty=nil,true
    end
end

-- Disable movement steering before the first step so a sideways input
-- cannot briefly turn the capsule. Give all flags back for special actions.
local function steering(s,pawn,walking,moving)
    if s.mounted or not valid(pawn) then return end
    local move = pawn.CharacterMovement
    local steer,face
    if walking then steer = false end
    if moving then face = true end
    flag(s,move,"bOrientRotationToMovement",steer)
    flag(s,move,"bUseControllerDesiredRotation",steer)
    flag(s,pawn,"bUseControllerRotationYaw",face)
    walkYaw(s,move,"RotationRate",walking)
    walkYaw(s,move,"WalkRotationRate",walking)
end

-- Change only the local player's live dodge/sprint bindings. The mapping
-- context and the shared InputAction assets must never be edited.
local function actionKey(m)
    return id(m.Action)..":"..m.Key.KeyName:ToString()
end
local function releaseEvasion(s,pc,waitForKeyUp,moveOnly)
    local input=valid(pc) and pc.PlayerInput
    local row=valid(input) and s.saved[id(input)]
    if not row then return end
    local maps=input.EnhancedActionMappings
    local pending=false
    for k,value in pairs(row) do
        local moveIndex=k:match("^brake(%d+)$")
        local index=tonumber(moveIndex or (not moveOnly and k:match("^evade(%d+)$")) or "")
        if index then
            local keep=false
            if index<=maps:GetArrayNum() then
                local m=maps[index]
                local ignored=m.bShouldBeIgnored
                if actionKey(m)==value and (ignored==true or ignored==1) then
                    -- Re-enabling a held key can look like a new press.
                    keep=not moveIndex and waitForKeyUp and pc:IsInputKeyDown({KeyName=m.Key.KeyName})
                    if not keep then m.bShouldBeIgnored=ignored==1 and 0 or false end
                end
            end
            if keep then pending=true else row[k],s.dirty=nil,true end
        end
    end
    if not moveOnly then s.blocking=pending end
    s.braking,s.resumeAfter=false,nil
end
-- The client maps DASH and EVASION independently. Resolve single keys
-- only, never suppress a modifier or movement key in a chord.
local function boundActions(pc,asset,actions)
    local handler=valid(pc.Player) and pc.Player.InputHandler
    if not valid(handler) or not valid(asset) then return end
    local buttons={}
    local function add(a,b,kind)
        if a and a>0 and b==0 then buttons[a]=kind end
    end
    handler.KeyboardBinds:ForEach(function(k,v)
        local kind=k:get()
        if kind==24 or kind==26 then
            local pair=v:get()
            add(pair.Bind1_Key1,pair.Bind1_Key2,kind)
            add(pair.Bind2_Key1,pair.Bind2_Key2,kind)
        end
    end)
    asset.IA_Default_Map:ForEach(function(k,v)
        if buttons[k:get()] then actions[id(v:get())]=buttons[k:get()] end
    end)
end
local function evasionBindings(s,pc,input,maps,count)
    local ic=pc.PlayerInputComponent
    local asset=valid(ic) and ic.DefaultInputActionDataAsset
    local evasion=valid(asset) and id(asset.Evasion) or 0
    local bindings,actions={},{}
    optional("action bindings",boundActions,pc,asset,actions)
    s.moveKeys={}
    for i=1,count do
        local m=maps[i]
        local action=m.Action
        if valid(action) then
            local name=action:GetFName():ToString()
            local key=m.Key.KeyName:ToString()
            local token=name:lower():gsub("^ia_","")
            local movement=key=="S" or key=="A" or key=="D" or key=="W"
            if movement and (token==key:lower() or token:find("move") or (valid(asset) and id(action)==id(asset.Move))) then
                s.moveKeys[#s.moveKeys+1]={index=i,action=id(action),key=key}
            end
            -- DASH (26) is distinct from EVASION (24). Let a sideways
            -- dodge play, then interrupt any sprint it leaves running.
            local kind=actions[id(action)]
            if not kind then
                if token=="dash" or token=="sprint" then kind=26
                elseif id(action)==evasion or token=="evasion" or token=="dodge"
                    or (name=="IA_Shift" and (key=="LeftShift" or key=="RightShift")) then kind=24 end
            end
            if kind and not movement then
                bindings[#bindings+1]={index=i,action=id(action),key=key,dash=kind==26}
            end
        end
    end
    s.input,s.count,s.bindings=id(input),count,bindings
end
local movementKeys
local function movementIntent(pc,move,yaw)
    -- Prefer current intent over velocity, which trails quick reversals.
    if not movementKeys then
        movementKeys={}
        for _,k in ipairs({"W","S","A","D"}) do movementKeys[k]={KeyName=FName(k)} end
    end
    if pc:IsInputKeyDown(movementKeys.S) then return true,false end
    if pc:IsInputKeyDown(movementKeys.W) then return false,false end
    if pc:IsInputKeyDown(movementKeys.A) or pc:IsInputKeyDown(movementKeys.D) then return false,true end
    local a=move:GetCurrentAcceleration()
    local radians=math.rad(yaw)
    local dot=a.X*math.cos(radians)+a.Y*math.sin(radians)
    local speed=math.sqrt(a.X*a.X+a.Y*a.Y)
    if speed<=0.1 then return false,false end
    return dot < -0.15*speed,math.abs(dot)<=0.15*speed
end
-- Only the runtime mapping for the held movement key is paused.
-- Let the physical key supply the next press, including future diagonals.
local function pauseDirection(s,input,maps,binding)
    if binding.index>maps:GetArrayNum() then return false end
    local m=maps[binding.index]
    local ignored=m.bShouldBeIgnored
    if id(m.Action)~=binding.action or m.Key.KeyName:ToString()~=binding.key
        or (ignored~=false and ignored~=0) then return false end
    save(s,input,"brake"..binding.index,actionKey(m))
    s.braking=true
    m.bShouldBeIgnored=ignored==0 and 1 or true
    return true
end
local function guardEvasion(s,pc,pawn,yaw)
    local move=pawn.CharacterMovement
    local grounded=not s.cursor and valid(move) and move.MovementMode==1
        and not pc:IsMoveInputIgnored()
    if grounded then s.back,s.side=movementIntent(pc,move,yaw) end
    if not Config.BlockBackwardSprintDodge and not Config.ForwardOnlySprint then return end
    if s.braking then
        local wait=s.resumeAfter and grounded and (s.side or s.back)
            and valid(pc.StaminaComponent) and pc.StaminaComponent.CurActionStateType==1
        if not wait then releaseEvasion(s,pc,false,true) end
    end
    local input=pc.PlayerInput
    if not valid(input) then return end
    local blockDodge=s.back and Config.BlockBackwardSprintDodge
    local blockDash=blockDodge or (Config.ForwardOnlySprint and (s.back or s.side))
    local filter=blockDodge and "both" or blockDash and "dash" or nil
    if s.blocking and (not filter or filter~=s.filter) then releaseEvasion(s,pc,grounded) end
    s.filter=filter
    if not blockDash then s.dashBreak=nil return end
    local maps=input.EnhancedActionMappings
    if not maps then return end
    local count=maps:GetArrayNum()
    if s.input~=id(input) or s.count~=count or not s.bindings or s.frames%90==0 then
        evasionBindings(s,pc,input,maps,count)
    end
    for _,binding in ipairs(s.bindings) do
        local m=maps[binding.index]
        -- Contexts can be rebuilt in place after a menu or team change.
        if id(m.Action)~=binding.action or m.Key.KeyName:ToString()~=binding.key then
            s.bindings=nil
        elseif binding.dash or blockDodge then
            local ignored=m.bShouldBeIgnored
            if ignored==false or ignored==0 then
                save(s,input,"evade"..binding.index,actionKey(m))
                s.blocking=true
                -- Re-arm after key up. Keep filtering while S is down
                -- even if the player releases A/D or was sprinting already.
                m.bShouldBeIgnored=ignored==0 and 1 or true
            end
        end
    end
    -- DASH can outlive the dodge key. Give an already running sprint
    -- a neutral input update. Restore the held directions once the
    -- identified stop finishes. No repeated pulses during a single DASH.
    local dash=valid(pc.StaminaComponent) and pc.StaminaComponent.CurActionStateType==5
    if not dash then s.dashBreak=nil return end
    if s.dashBreak then return end
    s.dashBreak=true
    s.heldMove,s.waitForMove,s.assisting={},nil,nil
    for _,binding in ipairs(s.moveKeys) do
        local key=binding.key
        if key~="W" and pc:IsInputKeyDown(movementKeys[key]) and pauseDirection(s,input,maps,binding) then
            s.heldMove[key]=binding
        end
    end
    if s.braking then
        s.backTime=0.24
    end
end

local function restoreCamera(s,pawn)
    if not liveActor(pawn) then return end
    local cam=pawn.CameraComponent
    if id(cam)~=s.cam or cam:IsBeingDestroyed() then return end
    local row=s.saved[s.cam]
    if row and row.absoluteYaw then
        cam:SetAbsolute(cam.bAbsoluteLocation,false,cam.bAbsoluteScale)
    end
    cam.bUsePawnControlRotation=s.control
    if not valid(pawn.CapsuleComponent) or id(cam.AttachParent)~=id(pawn.CapsuleComponent) then return end
    local parent=pawn.SpringArmComponent
    if id(parent)~=s.parent then
        parent=findById(pawn.CapsuleComponent,s.parent,"SceneComponent")
    end
    if attach(cam,parent,s.socket) then
        pose(cam,s.loc,s.rot)
    elseif Config.LogZoom then
        log("Original camera attachment unavailable during release")
    end
end

local function restoreSession(s,pc)
    pc=findById(pc,s.pc,"DsPlayerController")
    optional("restore evasion",releaseEvasion,s,pc)
    optional("restore pitch",pitch,s,pc,true)
    local pawn=findById(valid(pc) and pc.Pawn,s.pawn,s.mounted and "DsVehicleCharacter" or "DsPlayerCharacter")
    local person=findById(liveActor(pawn) and (s.mounted and pawn.Rider or pawn),s.person,"DsPlayerCharacter")
    if liveActor(person) then
        optional("restore gauge",releaseGauge,s,person)
        optional("restore character",appearance,s,person,true)
    end
    if liveActor(pawn) then
        optional("restore steering",steering,s,pawn)
        optional("restore camera",restoreCamera,s,pawn)
    end
end

local function leave(pc, reason)
    local s=active
    if not s then return end
    -- Release ownership before touching the outgoing team. Cleanup must
    -- never enter the global retry loop or clear the requested view.
    active=nil
    ModRef:SetSharedVariable(slot,"")
    optional("outgoing character cleanup",restoreSession,s,pc)
    if Config.LogZoom then log("Released camera (" .. reason .. ")") end
end

-- The player skeletons face mesh +Y, while the Unreal camera looks down
-- its own +X. Strip the skeleton's reference head rotation before turning
-- the camera. This keeps characters with differently tilted necks level.
local function mul(a,b)
    return {
        X=a.W*b.X+a.X*b.W+a.Y*b.Z-a.Z*b.Y,
        Y=a.W*b.Y-a.X*b.Z+a.Y*b.W+a.Z*b.X,
        Z=a.W*b.Z+a.X*b.Y-a.Y*b.X+a.Z*b.W,
        W=a.W*b.W-a.X*b.X-a.Y*b.Y-a.Z*b.Z,
    }
end
local function unit(q)
    local n = math.sqrt(q.X*q.X+q.Y*q.Y+q.Z*q.Z+q.W*q.W)
    assert(n > 0.0001 and n < 100,"invalid head rotation")
    return {X=q.X/n,Y=q.Y/n,Z=q.Z/n,W=q.W/n}
end
local function neutral(mesh,bone)
    local name = FName(bone or "head")
    local q = {X=0,Y=0,Z=0,W=1}
    for _=1,32 do
        local index = mesh:GetBoneIndex(name)
        assert(index >= 0,"missing bone in reference pose")
        q = mul(mesh:GetRefPoseTransform(index).Rotation,q)
        if index == 0 then
            q = unit(q)
            if bone then return q end
            -- Bone X should point upwards and -Y forwards in reference space.
            assert(2*(q.X*q.Z-q.Y*q.W)>0.8 and 2*(q.X*q.X+q.Z*q.Z)-1>0.8,
                "unexpected reference axes")
            return q
        end
        name = mesh:GetParentBone(name)
    end
    error("reference pose too deep")
end
local function inverse(q)
    return {X=-q.X,Y=-q.Y,Z=-q.Z,W=q.W}
end
-- No eye sockets on the sampled player rigs. Measure front locks and
-- accessories in head space, where +X points up and -Y points forward.
-- Bone origins approximate the surface. Do not follow animated strands.
local eyeProfiles={}
local function frontDepth(mesh,head,count)
    local nodes={head={q={X=0,Y=0,Z=0,W=1},x=0,y=0,z=0}}
    local depth=0
    -- Unreal's reference skeleton stores parents before their children.
    for i=head+1,count-1 do
        local name=mesh:GetBoneName(i)
        local p=nodes[mesh:GetParentBone(name):ToString():lower()]
        if p then
            local t=mesh:GetRefPoseTransform(i)
            local v=t.Translation
            local d=mul(mul(p.q,{X=v.X,Y=v.Y,Z=v.Z,W=0}),inverse(p.q))
            local x,y,z=p.x+d.X,p.y+d.Y,p.z+d.Z
            nodes[name:ToString():lower()]={q=unit(mul(p.q,t.Rotation)),x=x,y=y,z=z}
            -- Ignore trailing hair, wide ornaments, helper bones and weapons.
            if x>=-2 and x<=28 and math.abs(z)<=16 and -y<=25 then
                depth=math.max(depth,-y)
            end
        end
    end
    return depth
end
local function levelDistance(depth,scale)
    return math.min(19*scale,math.max(12*scale,depth+4*scale))
end
local function measureEyes(s,mesh,scale)
    local asset=mesh:GetSkeletalMeshAsset()
    if not valid(asset) then s.depth=nil return end
    local name=asset:GetFName():ToString()
    local key=name..":"..id(asset)
    if s.eyeKey==key then return end
    s.eyeKey,s.depth=key,nil
    local depth=eyeProfiles[key]
    if not depth then
        local count=mesh:GetNumBones()
        local head=mesh:GetBoneIndex(FName("head"))
        if head<0 or head>=count or count>1024 then s.eyeKey=nil return end
        depth=frontDepth(mesh,head,count)
        eyeProfiles[key]=depth
    end
    s.depth=depth
    if Config.LogZoom then
        log(("Eye clearance %s: front bones %.1f cm, level offset %.1f cm"):format(
            name,depth,math.max(Config.EyeForward*scale,levelDistance(depth,scale))))
    end
end
local k90 = math.sqrt(0.5)
local meshForward = {X=0,Y=0,Z=k90,W=k90}
local function correction(mesh)
    local ok,q = pcall(neutral,mesh)
    if not ok then
        log("Using default head axes: " .. tostring(q))
        q = {X=k90,Y=0,Z=k90,W=0}
    end
    return mul(inverse(q),meshForward)
end
local function asQuat(r)
    local yaw,pitch,roll = math.rad(r.Yaw)/2,-math.rad(r.Pitch)/2,-math.rad(r.Roll)/2
    return mul(mul({X=0,Y=0,Z=math.sin(yaw),W=math.cos(yaw)},
        {X=0,Y=math.sin(pitch),Z=0,W=math.cos(pitch)}),
        {X=math.sin(roll),Y=0,Z=0,W=math.cos(roll)})
end
local function blend(a,b,t)
    if not a or t>=1 then return b end
    -- Quaternions q and -q represent the same pose. Use the short arc.
    local u = 1-t
    if a.X*b.X+a.Y*b.Y+a.Z*b.Z+a.W*b.W < 0 then t = -t end
    return unit({X=u*a.X+t*b.X,Y=u*a.Y+t*b.Y,Z=u*a.Z+t*b.Z,W=u*a.W+t*b.W})
end
local function signed(angle) return (angle+180)%360-180 end
local strength = math.max(0,math.min(100,Config.FollowStrength))/100

-- A 179 to -179 degree turn is continuous at full strength but multiplying
-- each by 0.5 would flip the view. Limit the speed of the scaled offset,
-- never the speed of the mouse. Preserve the original 100% behavior.
local function scaledTurn(angle,previous,dt)
    local target = angle*strength
    if not previous or strength == 1 then return target end
    local step = 540*dt
    return previous+math.max(-step,math.min(step,target-previous))
end

local function headOffsets(s,mesh,dt)
    if s.rig ~= id(mesh) then
        s.rig,s.align,s.view = id(mesh),correction(mesh),nil
    end
    -- Get the animation in the rider's own frame. Removing the full mesh
    -- rotation cancels body turns and mount banking before smoothing.
    if not s.view then
        s.turn,s.tilt,s.lastYaw,s.lastRoll=nil,nil,nil,nil
    end
    local body = mul(asQuat(mesh:K2_GetComponentRotation()),meshForward)
    local head = mul(asQuat(mesh:GetSocketRotation(FName("head"))),s.align)
    local q = unit(mul(inverse(body),head))
    local rate = Config.FollowSmoothing
    q = blend(s.view,q,rate > 0 and 1-math.exp(-dt/rate) or 1)
    s.view = q
    local x,y,z,w = q.X,q.Y,q.Z,q.W
    local fx,fy,fz = 1-2*(y*y+z*z),2*(x*y+w*z),2*(x*z-w*y)
    local yaw = math.deg(math.atan(fy,fx))
    local roll = math.deg(math.atan(-2*(y*z+w*x),1-2*(x*x+y*y)))
    if fx*fx+fy*fy < 0.000001 then
        yaw,roll = s.lastYaw or 0,s.lastRoll or 0
    end
    s.lastYaw,s.lastRoll = yaw,roll
    -- Add only this frame's filtered pose to the fresh mouse direction.
    -- Keep input out of the filter and never feed the result into aiming.
    local nod = math.deg(math.asin(math.max(-1,math.min(1,fz))))*strength
    s.turn = scaledTurn(yaw,s.turn,dt)
    s.tilt = scaledTurn(roll,s.tilt,dt)
    local motion=1-s.idleMix
    return s.turn*motion,nod*motion,s.tilt*motion
end

-- Mouse input remains independent of the animated camera rotation.
local follow = Config.HeadFollow
if Config.LogZoom then
    log(follow and ("Head follow ON (%g%%)"):format(strength*100) or "Head follow OFF")
end

-- This only runs with the first-person camera attached on foot.
-- Dynamic montages have names like AnimMontage_2147459948. Inspect
-- their sequence so a movement start or stop does not look like a skill.
local function clipName(montage)
    if not valid(montage) then return "none" end
    local name=montage:GetFName():ToString()
    if name:find("^AnimMontage_") then
        local tracks=montage.SlotAnimTracks
        if tracks and tracks:GetArrayNum()>0 then
            local segments=tracks[1].AnimTrack.AnimSegments
            if segments and segments:GetArrayNum()>0 then
                local sequence=segments[1].AnimReference
                if valid(sequence) then return sequence:GetFName():ToString() end
            end
        end
    end
    return name
end
local function movementClip(name)
    if name:find("attack") or name:find("skill") or name:find("atk")
        or name:find("hit") or name:find("evade") or name:find("dodge")
        or name:find("evasion") or name:find("jump") then return false end
    return name:find("walk") or name:find("run") or name:find("dash")
        or name:find("move") or name:find("turn") or name:find("sprint")
        or name:find("pivot") or name:find("brake") or name:find("locomotion")
end
-- Use the actor's forward axis, not the spinning head socket. Sprint and
-- other ordinary movement clips still use the existing facing controls.
local yawLimit=math.max(0,math.min(180,Config.AnimationYawLimit))
local function actionOwnsFacing(pc,pawn)
    local stamina=pc.StaminaComponent
    local action=valid(stamina) and stamina.CurActionStateType
    if action==4 or action==26 then return true end -- evasion or scripted action
    local montage=pawn:GetCurrentMontage()
    if valid(montage) then
        return not movementClip(clipName(montage):lower())
    end
    if action==5 then return false end
    if pawn:IsPlayingRootMotion() then return true end
    local anim=valid(pawn.Mesh) and pawn.Mesh:GetAnimInstance()
    return valid(anim) and anim:IsAnyMontagePlaying()
end

-- Reconstruct the animated bone's forward direction using its reference
-- rotation. The game uses mesh +Y as forward and UE uses camera +X.
local yawBone=({Spine="spine_03",Pelvis="Pelvis"})[Config.YawReference]
local function boneHeading(s,mesh)
    local asset=id(mesh:GetSkeletalMeshAsset())
    if asset==0 then return end
    if s.yawAsset~=asset then
        local ok,ref=pcall(neutral,mesh,yawBone)
        s.yawAsset,s.boneWindow=asset,nil
        s.yawFix=ok and mul(inverse(ref),meshForward) or nil
    end
    if not s.yawFix then return end
    local q=unit(mul(asQuat(mesh:GetSocketRotation(FName(yawBone))),s.yawFix))
    local x,y=1-2*(q.Y*q.Y+q.Z*q.Z),2*(q.X*q.Y+q.W*q.Z)
    if x*x+y*y<0.0225 then
        -- Looking nearly straight up/down has no stable horizontal heading.
        return s.boneWindow and s.boneWindow.heading
    end
    return math.deg(math.atan(y,x))
end

-- Carry the visible view along only when the moving limit reaches it.
-- Keep unwrapped steps across the +/-180 seam. Bone motion never enters
-- control rotation, which remains relative to the gameplay actor.
local function boneWindowYaw(s,heading,goal)
    local w=s.boneWindow
    local delta
    if w then
        delta=w.angle+signed(goal-w.goal)-signed(heading-w.heading)
    else
        w={}
        s.boneWindow=w
        delta=signed(goal+(s.returnYaw or 0)-heading)
    end
    w.angle=math.max(-yawLimit,math.min(yawLimit,delta))
    w.goal,w.heading=goal,heading
    local shown=signed(heading+w.angle)
    s.returnYaw=signed(shown-goal)
    return shown
end

local function returnFromBone(s,aim,dt)
    s.boneWindow=nil
    if not s.returnYaw then return end
    local shift=s.returnYaw*math.exp(-dt/0.075)
    if math.abs(shift)<0.05 then s.returnYaw=nil return end
    s.returnYaw=shift
    return {Yaw=signed(aim.Yaw+shift),Pitch=aim.Pitch,Roll=aim.Roll}
end

local function limitActionYaw(s,pc,pawn,control,view,dt)
    if s.cursor or s.keepFacing or not actionOwnsFacing(pc,pawn) then
        s.limitYaw=nil
        if yawBone then return returnFromBone(s,view or control,dt) or view end
        return view
    end
    local body=pawn:K2_GetActorRotation().Yaw
    local delta=signed(control.Yaw-body)
    if s.limitYaw then
        -- Track the short mouse and body steps separately. A fast flick
        -- past the rear seam must stay on the same side of the neck.
        delta=s.limitDelta+signed(control.Yaw-s.limitYaw)-signed(body-s.limitBody)
    end
    local mouse=math.max(-yawLimit,math.min(yawLimit,delta))
    local desired=signed(body+mouse)
    local aim=view or control
    local offset=signed(aim.Yaw-control.Yaw)
    local shown=math.max(-yawLimit,math.min(yawLimit,mouse+offset))
    local result={Yaw=signed(body+shown),Pitch=aim.Pitch,Roll=aim.Roll}
    -- Discard excess mouse travel at the stop. Never feed an animated
    -- head offset into aiming or leave a persistent camera-manager limit.
    if math.abs(delta-mouse)>0.0001 then
        pc:SetControlRotation({Yaw=desired,Pitch=control.Pitch,Roll=control.Roll})
        s.controlYaw=desired
    end
    s.limitYaw,s.limitDelta,s.limitBody=desired,mouse,body
    if yawBone then
        local ok,heading=pcall(boneHeading,s,pawn.Mesh)
        if ok and heading then
            result.Yaw=boneWindowYaw(s,heading,signed(desired+offset))
        else
            s.boneWindow,s.returnYaw=nil,nil
        end
    end
    return result
end

-- CLIENT_ACTION also covers idle animations. Check the underlying
-- sequence on generated montages before using the broader combat tag.
local combatScale=math.max(0,math.min(100,Config.CombatFollow))/100
local function combatPose(pc,pawn,mesh)
    local stamina=pc.StaminaComponent
    local action=valid(stamina) and stamina.CurActionStateType
    if action==4 then return true end -- EVASION
    local montage=pawn:GetCurrentMontage()
    if not valid(montage) then
        if action~=26 or not pawn:IsPlayingRootMotion() then return false end
    else
        local name=clipName(montage):lower()
        if name:find("attack") or name:find("atk") or name:find("skill")
            or name:find("combo") or name:find("ultimate") or name:find("finisher")
            or name:find("dodge") or name:find("evade") or name:find("evasion") then
            return true
        end
        if name:find("idle") or name:find("stand") or movementClip(name) then return false end
    end
    local anim=mesh:GetAnimInstance()
    return (valid(anim) and anim.ActionTagCategory==2) or (action==26 and pawn:IsPlayingRootMotion())
end

-- Movement input can pass through STAND for one or two updates during
-- a reversal or the sprint stop. Keep the camera steady through the gap.
local moveScale=math.max(0,math.min(100,Config.MovementFollow))/100
local function movingOnFoot(s,pc,pawn,dt)
    local move,stamina=pawn.CharacterMovement,pc.StaminaComponent
    if s.combatNow or not valid(move) or not valid(stamina) then
        s.stepHold=0
        return false
    end
    local action=stamina.CurActionStateType
    if action==5 or (move.MovementMode==1 and action==2) or s.braking then
        s.stepHold=0.12
        return true
    end
    if action~=1 or move.MovementMode~=1 then s.stepHold=0 return false end
    local v=move.Velocity
    local a=move:GetCurrentAcceleration()
    if v.X*v.X+v.Y*v.Y>25 or a.X*a.X+a.Y*a.Y>0.01 then s.stepHold=0.12 end
    s.stepHold=math.max(0,(s.stepHold or 0)-dt)
    return s.stepHold>0
end

local function followMode(s,pc,pawn,mesh,dt)
    s.combatNow=combatPose(pc,pawn,mesh)
    if moveScale>=1 then return end
    local moving=movingOnFoot(s,pc,pawn,dt)
    local mix=s.walkMix or 0
    if moving then
        mix=math.min(1,mix+dt/0.08)
    else
        mix=math.max(0,mix-dt/0.18)
    end
    s.walkMix,s.walking=mix,moving
end

-- Steady the eye around the character's own starting height and neck
-- position. Let large stance changes through and keep the eye clearance
-- check below. Capsule translation and mouse yaw are never filtered.
local function walkPosition(s,pawn,x,y,z)
    local amount=(1-moveScale)*(s.walkMix or 0)
    if amount==0 then
        s.walkZ,s.walkForward=nil,nil
        return x,y,z
    end
    local yaw=math.rad(pawn:K2_GetActorRotation().Yaw)
    local c,sn=math.cos(yaw),math.sin(yaw)
    local f=x*c+y*sn
    s.walkForward=math.max(f-5,math.min(f+5,s.walkForward or f))
    s.walkZ=math.max(z-8,math.min(z+8,s.walkZ or z))
    return x+(s.walkForward*c-x)*amount,y+(s.walkForward*sn-y)*amount,z+(s.walkZ-z)*amount
end

-- Fade the last visible offset, never the player's aim. At zero combat
-- follow skip the spinning pose entirely so it cannot trail into recovery.
local function animatedView(s,mesh,dt,control)
    local scale=s.walking and moveScale or 1-(1-moveScale)*(s.walkMix or 0)
    local startFade=s.walking and not s.wasWalking
    s.wasWalking=s.walking
    if s.combatNow then
        scale=1
        if not s.inAttack then s.inAttack,startFade=true,true end
        s.quiet=0
    elseif s.inAttack then
        s.quiet=s.quiet+dt
        if s.quiet>=0.38 then s.inAttack=false end
    end
    if s.inAttack then
        -- Hold across combo gaps and recover toward the current gait.
        local t=math.max(0,(s.quiet-0.16)/0.22)
        local held=s.walking and math.min(scale,combatScale) or combatScale
        scale=held+(scale-held)*t*t*(3-2*t)
    end
    if startFade and scale<1 then
        s.fromYaw,s.fromPitch,s.fromRoll=s.offsetYaw or 0,s.offsetPitch or 0,s.offsetRoll or 0
        s.fade=1
    end
    local yaw,nod,roll=0,0,0
    if scale==0 then
        s.view=nil
    else
        yaw,nod,roll=headOffsets(s,mesh,dt)
        yaw,nod,roll=yaw*scale,nod*scale,roll*scale
    end
    if s.fade and s.fade>0 then
        s.fade=math.max(0,s.fade-dt/0.06)
        local f=s.fade
        yaw,nod,roll=yaw+(s.fromYaw-yaw)*f,nod+(s.fromPitch-nod)*f,roll+(s.fromRoll-roll)*f
    end
    s.offsetYaw,s.offsetPitch,s.offsetRoll=yaw,nod,roll
    return {
        Yaw=signed(control.Yaw+yaw),
        Pitch=math.max(s.up and -89 or minPitch,math.min(89,signed(control.Pitch)+nod)),
        Roll=signed(control.Roll+roll),
    }
end

-- The one-frame input break ends DASH, but the game can keep moving
-- the capsule in MOVE_Custom / SnatchMove long after the montage ends.
-- Only act on the stop that immediately follows our own grounded break.
-- Other uses of this movement mode include dodges and combat actions.
local function releaseDirection(pc,held)
    local lib=StaticFindObject("/Script/Engine.Default__SubsystemBlueprintLibrary")
    local cls=StaticFindObject("/Script/EnhancedInput.EnhancedInputLocalPlayerSubsystem")
    if not valid(lib) or not valid(cls) then return end
    local sub=lib:GetLocalPlayerSubSystemFromPlayerController(pc,cls)
    if not valid(sub) or not sub.InjectInputVectorForAction then return end
    local maps=pc.PlayerInput.EnhancedActionMappings
    for key,binding in pairs(held) do
        if binding.index<=maps:GetArrayNum() and pc:IsInputKeyDown(movementKeys[key]) then
            local m=maps[binding.index]
            if id(m.Action)==binding.action and m.Key.KeyName:ToString()==key
                and (m.bShouldBeIgnored==true or m.bShouldBeIgnored==1)
                and m.Action:GetFName():ToString():lower()=="ia_"..key:lower() then
                sub:InjectInputVectorForAction(m.Action,{X=0,Y=0,Z=0},{},{})
            end
        end
    end
end
local function finishDashSlide(s,pc,pawn,dt)
    local move,stamina=pawn.CharacterMovement,pc.StaminaComponent
    if not valid(move) or not valid(stamina) then return end
    local mode,custom=move.MovementMode,move.CustomMovementMode
    local state=stamina.CurActionStateType
    if s.resumeAfter then
        s.resumeAfter=s.resumeAfter-dt
        if s.resumeAfter<=0 or id(pawn:GetCurrentMontage())~=s.exitMontage then
            s.resumeAfter=nil
        end
        return
    end
    if not s.braking or s.cursor or state~=1 or mode~=6 or custom~=3
        or pc:IsMoveInputIgnored() then return end
    local montage=pawn:GetCurrentMontage()
    local clip=clipName(montage):lower()
    if not movementClip(clip) or not (clip:match("dash_end_ani$") or clip:match("dash_end_ani_composite$")) then return end
    -- Cancel physical drift, but let this instance finish and deliver
    -- its normal animation notifications. Releasing input during the
    -- stop can leave the action handler in STAND for the entire hold.
    move:StopMovementImmediately()
    move:SetMovementMode(1,0)
    -- The ignored frame cancels sprint but can leave the action's
    -- pressed trigger latched. Supply zero only AFTER confirmed dash end,
    -- while the mapping is still paused. A real press will follow naturally.
    if s.heldMove and not pc:IsInputKeyDown(movementKeys.W) then
        optional("release direction",releaseDirection,pc,s.heldMove)
    end
    s.exitMontage=id(montage)
    s.resumeAfter=0.32 -- failsafe only, normally released on clip completion
    local anim=pawn.Mesh:GetAnimInstance()
    if valid(anim) then anim:Montage_SetPlayRate(montage,8.0) end
end
local function resumeHeldMove(s,pc,pawn,yaw,dt)
    local held=s.heldMove
    if not held or s.braking and not s.resumeAfter then return end
    local move,stamina=pawn.CharacterMovement,pc.StaminaComponent
    if s.cursor or not valid(move) or move.MovementMode~=1 or not valid(stamina)
        or stamina.CurActionStateType~=1 or pc:IsMoveInputIgnored()
        or pc:IsInputKeyDown(movementKeys.W) then
        s.heldMove=nil
        return
    end
    for key in pairs(held) do
        if not pc:IsInputKeyDown(movementKeys[key]) then held[key]=nil end
    end
    if not next(held) then s.heldMove=nil return end
    if s.braking or (s.exitMontage and id(pawn:GetCurrentMontage())==s.exitMontage) then return end
    if pawn:IsPlayingRootMotion() or valid(pawn:GetCurrentMontage()) then s.heldMove=nil return end
    if not s.waitForMove then
        s.waitForMove=0
        return
    end
    s.waitForMove=s.waitForMove+dt
    if s.waitForMove<0.045 then return end
    -- Only assist a missed press. The game's movement state takes over
    -- immediately once it starts walking. Never feed an unheld direction.
    if not s.assisting then
        local v=move.Velocity
        if v.X*v.X+v.Y*v.Y>25 then s.heldMove=nil return end
        s.assisting=true
    end
    local pending=pawn:GetPendingMovementInputVector()
    if pending.X*pending.X+pending.Y*pending.Y>0.0001 then return end
    local x=held.S and -1 or 0
    local y=(held.D and 1 or 0)-(held.A and 1 or 0)
    local length=math.sqrt(x*x+y*y)
    if length==0 then return end
    local a=math.rad(yaw)
    local c,sn=math.cos(a),math.sin(a)
    pawn:AddMovementInput({X=(x*c-y*sn)/length,Y=(x*sn+y*c)/length,Z=0},1.0,false)
end
-- Share one decision between character steering and the camera. A lateral
-- tap can finish before its turn clip appears, or while it is blending out.
local function directionTransition(s,pc,pawn,dt)
    local move,stamina=pawn.CharacterMovement,pc.StaminaComponent
    local state=valid(stamina) and stamina.CurActionStateType
    if s.cursor or not valid(move) or (state~=1 and state~=2 and state~=5) or pc:IsMoveInputIgnored() then
        s.backTime,s.sideTime=0,0
        return
    end
    s.backTime=(s.back or s.braking) and 0.24 or math.max(0,(s.backTime or 0)-dt)
    s.sideTime=s.side and 0.24 or math.max(0,(s.sideTime or 0)-dt)
    if s.backTime<=0 and s.sideTime<=0 then return end
    local montage=pawn:GetCurrentMontage()
    local name=valid(montage) and clipName(montage):lower() or nil
    if Config.Strafe and move.MovementMode==1 and state~=5 then
        local movement=name and movementClip(name)
        if not name or movement or name:find("^animmontage_%d+$") then
            s.keepFacing=true
            -- A recognized turn may outlast the key tap. Cover its last
            -- frames even if the montage pointer clears before root motion.
            if movement and s.sideTime>0 then s.sideTime=math.max(s.sideTime,0.12) end
        end
    end
    -- Only backward input can trigger the existing stop-animation fix.
    if not name or s.backTime<=0 then return end
    if name:find("dash_end") then return end
    -- Only blend out a named locomotion stop in the short window
    -- following backpedaling. Never stop an unknown or combat montage.
    if (Config.BlockBackwardSprintDodge or Config.ForwardOnlySprint) and (state==1 or state==2) and movementClip(name)
        and (name:find("stop") or name:find("brake") or name:find("slide"))
        and id(montage)~=s.stopped then
        local anim=pawn.Mesh:GetAnimInstance()
        if valid(anim) then
            s.stopped=id(montage)
            anim:Montage_Stop(0.04,montage)
        end
    end
end
local function locomotion(pc,pawn,s)
    local move,stamina = pawn.CharacterMovement,pc.StaminaComponent
    if not valid(move) or move.MovementMode ~= 1 or not valid(stamina)
        or pc:IsMoveInputIgnored() then return false end
    local action = stamina.CurActionStateType
    if action ~= 1 and action ~= 2 and action ~= 5 then return false end
    if s.keepFacing then return true,true end
    if pawn:IsPlayingRootMotion() then return false end
    if action == 5 then return true,true end
    local anim = pawn.Mesh:GetAnimInstance()
    if not valid(anim) or anim:IsAnyMontagePlaying() then return false end
    if action == 2 then return true,true end
    local v,a = move.Velocity,move:GetCurrentAcceleration()
    return true,v.X*v.X+v.Y*v.Y > 1 or a.X*a.X+a.Y*a.Y > 0.01
end

local function facingUpdate(s,pc,pawn,yaw,dt)
    local last,catching = s.controlYaw,s.catching
    s.controlYaw,s.catching = yaw,false
    if s.cursor then s.hold=0 steering(s,pawn) return end
    local walking,moving = locomotion(pc,pawn,s)
    -- Reversing A/D or W/S briefly reports STAND between steps.
    if not walking or not Config.Strafe then s.hold=0
    elseif moving then s.hold=0.12
    else s.hold=math.max(0,(s.hold or 0)-dt) end
    if s.hold>0 and Config.TurnWhileIdle then moving=true end
    -- Let the native controller hold an already aligned idle facing
    -- through the first movement tick, before velocity appears in Lua.
    local ready=walking and not moving and Config.Strafe and Config.TurnWhileIdle
        and Config.IdleTurnSpeed>0 and math.abs(signed(yaw-pawn:K2_GetActorRotation().Yaw))<0.1
    steering(s,pawn,Config.Strafe and walking,Config.Strafe and (moving or ready))
    if not walking then return end
    if moving then
        if not Config.Strafe then return end
    elseif not Config.TurnWhileIdle or Config.IdleTurnSpeed <= 0 or not last
        or (not catching and math.abs(signed(yaw-last))<0.001) then
        return
    end

    -- Correct any game-driven facing on the first step. Never rotate
    -- the input vector or steer toward an animated head offset.
    local facing = pawn:K2_GetActorRotation()
    local delta = signed(yaw-facing.Yaw)
    if math.abs(delta)<0.01 then return end
    local limit = moving and 180 or Config.IdleTurnSpeed*math.min(dt,0.05)
    local step = math.max(-limit,math.min(limit,delta))
    local ok = pawn:K2_SetActorRotation(
        {Pitch=facing.Pitch,Yaw=signed(facing.Yaw+step),Roll=facing.Roll},false)
    if ok == false then return end
    s.catching = math.abs(delta-step)>0.01
    -- Rotate the saved head displacement with the body so the positional
    -- smoothing does not make the camera lag sideways during a turn.
    if s.x then
        -- A correction for unwanted body yaw must not rotate the saved
        -- camera offset. During walking only genuine mouse turns count.
        local angle = moving and signed(yaw-(last or yaw)) or step
        local c,t = math.cos(math.rad(angle)),math.sin(math.rad(angle))
        s.x,s.y = c*s.x-t*s.y,t*s.x+c*s.y
    end
end

-- During a familiar climb the direction toward the rider's feet can be
-- almost horizontal. Use the torso, not the animated head or mount root.
local upright = {X=0,Y=0,Z=1}
local function direction(x,y,z)
    local n = math.sqrt(x*x+y*y+z*z)
    if n > 0.00001 then return {X=x/n,Y=y/n,Z=z/n} end
end
local function climbPose(pc,pawn,mesh)
    local stamina = pc.StaminaComponent
    local action = valid(stamina) and stamina.CurActionStateType
    local climbing = action==6 or action==7 or action==8 or action==28
    if not climbing then
        local anim = valid(pawn.Mesh) and pawn.Mesh:GetAnimInstance()
        local state = valid(anim) and anim.CurVehicleState
        climbing = state==7 or state==8
    end
    if not climbing then return end
    local base,neck = FName("spine_01"),FName("neck_01")
    if mesh:GetBoneIndex(base)<0 or mesh:GetBoneIndex(neck)<0 then return end
    local a,b = mesh:GetSocketLocation(base),mesh:GetSocketLocation(neck)
    local x,y,z = b.X-a.X,b.Y-a.Y,b.Z-a.Z
    local len2 = x*x+y*y+z*z
    if len2>25 and len2<22500 then return direction(x,y,z) end
end

local function updateTorso(s,pc,pawn,mesh,dt)
    local ok,axis = pcall(climbPose,pc,pawn,mesh)
    if not ok then
        if not warnings.climb then log("Climb pose unavailable: "..tostring(axis)) warnings.climb=true end
        axis=nil
    end
    if not axis and not s.up then return end
    if axis and not s.up and Config.LogZoom then
        log(("Familiar climb, torso tilt %.1f degrees"):format(math.deg(math.acos(axis.Z))))
    end
    local old = s.up or upright
    local goal = axis or upright
    local t = s.frames==0 and 1 or 1-math.exp(-dt/0.04)
    s.up = direction(old.X+(goal.X-old.X)*t,old.Y+(goal.Y-old.Y)*t,old.Z+(goal.Z-old.Z)*t) or goal
    if not axis and s.up.Z>0.99999 then s.up=nil end
end

-- Intersect the current mouse yaw's vertical plane with the cone around
-- the rider's feet. Select the first boundary reached when looking down.
-- This preserves world yaw and roll, even when the wall is vertical.
local downLimit = math.sin(math.rad(-minPitch))
local function climbFloor(up,yaw)
    local r = math.rad(yaw)
    local a = -up.X*math.cos(r)-up.Y*math.sin(r)
    local b = up.Z
    local radius = math.sqrt(a*a+b*b)
    if radius<0.00001 or (a<=0 and b<=0) then return -89 end
    local angle = math.deg(math.atan(a,b)-math.asin(math.min(1,downLimit/radius)))
    -- When the yaw misses the cone, ease out the remaining restriction
    -- instead of dropping the pitch floor abruptly at the tangent.
    if radius<downLimit then
        local t=math.max(0,1-(downLimit-radius)/0.28)
        angle=-89+(angle+89)*t*t*(3-2*t)
    end
    return math.max(-89,math.min(89,angle))
end

local function climbAim(up,aim)
    local pitchAngle = math.max(climbFloor(up,aim.Yaw),signed(aim.Pitch))
    local y,p = math.rad(aim.Yaw),math.rad(pitchAngle)
    local x = math.cos(y)*math.cos(p)
    local lateral = math.sin(y)*math.cos(p)
    local z = math.sin(p)
    local dot = x*up.X+lateral*up.Y+z*up.Z
    local down = math.deg(math.asin(math.max(-1,math.min(1,-dot))))
    -- Keep the camera forward of the neck even at maximum down pitch.
    -- Looking along the spine has no unique tangent. Blend toward the
    -- sight line near that pole so the eye offset never snaps sideways.
    local k = dot*math.min(1,math.max(0,(1-dot)/0.2))
    local tangent = direction(x-k*up.X,lateral-k*up.Y,z-k*up.Z) or up
    return {Yaw=aim.Yaw,Pitch=pitchAngle,Roll=aim.Roll},down,tangent
end

-- The default and scripted idle poses alternate between STAND and
-- CLIENT_ACTION. A stationary attack can use the latter as well.
local steadyWeight=1-math.min(100,math.max(0,Config.IdleSway))/100
local function resting(pc,pawn)
    local move,stamina=pawn.CharacterMovement,pc.StaminaComponent
    if not valid(move) or move.MovementMode~=1 or not valid(stamina) then return false end
    local action=stamina.CurActionStateType
    if action~=1 and action~=26 then return false end
    local v=move.Velocity
    if v.X*v.X+v.Y*v.Y+v.Z*v.Z>1 then return false end
    local a=move:GetCurrentAcceleration()
    if a.X*a.X+a.Y*a.Y>0.01 then return false end
    if action==26 then
        -- A long idle animation shares CLIENT_ACTION with other scripted
        -- poses. With HeadFollow on it should receive normal head tracking.
        if follow and strength>0 then return true,true end
        local montage=pawn:GetCurrentMontage()
        if valid(montage) then
            local name=montage:GetFName():ToString():lower()
            if name:find("attack") or name:find("skill") or name:find("atk")
                or name:find("dodge") or name:find("evade") or name:find("hit") then return false end
        end
    end
    return true
end
local function idleWeight(s,pc,pawn,dt,x,y)
    if s.mounted or steadyWeight==0 then return end
    local still,animated=resting(pc,pawn)
    s.rest=still and (s.rest or 0)+dt or 0
    local w=s.steady or 0
    if not still or animated then
        -- Fade to the current filtered pose. Keep the standing timer
        -- across idle animations so sway settles again as soon as they end.
        w=math.max(0,w-dt/0.14)
    elseif s.rest>=0.6 then
        w=math.min(1,w+dt/0.35)
    end
    s.steady=w
    if w==0 then s.anchor=nil return end
    local yaw=math.rad(pawn:K2_GetActorRotation().Yaw)
    local c,sn=math.cos(yaw),math.sin(yaw)
    -- Keep the forward neck position, center the eyes laterally and
    -- let the anchor turn with the character. Preserve live head height.
    if not s.anchor then s.anchor=math.max(-6,math.min(12,x*c+y*sn)) end
    s.ax,s.ay=c*s.anchor,sn*s.anchor
    s.idleMix=steadyWeight*w*w*(3-2*w)
end

-- Track the rider's animated head even when the familiar owns the camera.
-- Filter the displacement relative to the capsule so travel itself has no lag.
-- Keep the physical eye offset horizontal even when the head pitches down.
local function position(s, pc, pawn, person, cam)
    local control = pc:GetControlRotation()
    local dt = math.max(0.001,UE.GetGameplayStatics():GetWorldDeltaSeconds(pc))
    if not s.mounted and s==active and (Config.BlockBackwardSprintDodge or Config.ForwardOnlySprint or Config.Strafe) then
        s.back,s.side,s.keepFacing=false,false,false
        if s.braking then
            optional("dash stop movement",finishDashSlide,s,pc,pawn,dt)
        end
        optional("backward guard",guardEvasion,s,pc,pawn,control.Yaw)
        optional("direction transition",directionTransition,s,pc,pawn,dt)
        if s.heldMove then optional("resume strafe",resumeHeldMove,s,pc,pawn,control.Yaw,dt) end
    end
    if not s.mounted and s == active and (Config.Strafe or Config.TurnWhileIdle) then
        local ok,err = pcall(facingUpdate,s,pc,pawn,control.Yaw,dt)
        if not ok then
            optional("restore steering",steering,s,pawn)
            if not warnings.facing then log("Facing unavailable: " .. tostring(err)) warnings.facing=true end
        end
    end
    local root = pawn.CapsuleComponent:K2_GetComponentLocation()
    local mesh = person.Mesh
    local h
    local hasHead = valid(mesh) and mesh:GetBoneIndex(FName("head")) >= 0
    if hasHead then
        h = mesh:GetSocketLocation(FName("head"))
    end
    if not h then
        local p = person:K2_GetActorLocation()
        h = {X=p.X,Y=p.Y,Z=p.Z+person.CapsuleComponent:GetScaledCapsuleHalfHeight()*0.75}
    end
    local x,y,z = h.X-root.X,h.Y-root.Y,h.Z-root.Z
    local rawX,rawY,rawZ=x,y,z
    local distance = x*x+y*y+z*z
    if distance > (s.mounted and 1500 or 350)^2 then return false end
    local rate = Config.Stabilize
    if s.z and rate > 0 then
        local a = 1-math.exp(-dt/rate)
        x,y,z = s.x+(x-s.x)*a,s.y+(y-s.y)*a,s.z+(z-s.z)*a
    end
    s.x,s.y,s.z = x,y,z
    s.idleMix=0
    if not s.mounted and hasHead then
        optional("idle stability",idleWeight,s,pc,pawn,dt,x,y)
        if s.idleMix>0 then
            x,y=x+(s.ax-x)*s.idleMix,y+(s.ay-y)*s.idleMix
        end
    end
    if s.mounted and hasHead then updateTorso(s,pc,pawn,mesh,dt) else s.up=nil end
    if not s.mounted and hasHead then
        optional("follow mode",followMode,s,pc,pawn,mesh,dt)
        if moveScale<1 then x,y,z=walkPosition(s,pawn,x,y,z) end
    else
        s.walkMix,s.walking,s.wasWalking,s.stepHold=nil,nil,nil,nil
        s.walkZ,s.walkForward,s.combatNow=nil,nil,nil
    end
    pitch(s,pc,false,s.up and climbFloor(s.up,control.Yaw))
    local view
    if follow and strength > 0 and hasHead then
        local ok,result = pcall(animatedView,s,mesh,dt,control)
        if ok then
            view = result
        else
            follow = false
            log("Head follow unavailable, returning to mouse look: " .. tostring(result))
        end
    else
        s.view,s.inAttack,s.fade=nil,nil,nil
        s.offsetYaw,s.offsetPitch,s.offsetRoll=nil,nil,nil
    end
    if yawLimit>0 and yawLimit<180 and not s.mounted then
        local ok,limited=pcall(limitActionYaw,s,pc,pawn,control,view,dt)
        if ok then
            view=limited
        else
            s.limitYaw=nil
            if not warnings.yaw then log("Animation yaw limit unavailable: "..tostring(limited)) warnings.yaw=true end
        end
    end
    local aim = view or control
    local yaw = math.rad(aim.Yaw)
    local down = -signed(aim.Pitch)
    local up,tangent = s.up or upright,nil
    if s.up then
        view,down,tangent=climbAim(s.up,aim)
    else
        tangent={X=math.cos(yaw),Y=math.sin(yaw),Z=0}
    end
    local clearance = math.max(0,math.min(1,(down+minPitch+20)/20))
    clearance = clearance*clearance*(3-2*clearance)
    local scale = math.max(0.65,math.min(1.35,person.CapsuleComponent:GetScaledCapsuleHalfHeight()/90))
    local forward = Config.EyeForward*scale
    if Config.AutoEyeClearance and hasHead then
        if s.frames%45==0 or s.eyeMesh~=id(mesh) then
            s.eyeMesh=id(mesh)
            optional("eye clearance",measureEyes,s,mesh,scale)
        end
        if s.depth then
            local lookUp=math.min(1,math.max(0,(-down-5)/50))
            local level=levelDistance(s.depth,scale)
            local margin=3*scale*lookUp*lookUp*(3-2*lookUp)
            -- Allow small sway within the padding. At run start the filtered
            -- eye may lag behind a lunging head. Correct only forward lag,
            -- without feeding it into the next frame's smoothing state.
            local lag=(rawX-x)*tangent.X+(rawY-y)*tangent.Y+(rawZ-z)*tangent.Z
            local catchup=math.min(8*scale,math.max(0,lag-1.5*scale))
            forward=math.max(forward,level+margin+catchup)
        end
    end
    forward=forward+Config.NeckClearance*clearance*scale
    local height = Config.EyeUp*scale
    local target = {X=root.X+x+tangent.X*forward+up.X*height,
                    Y=root.Y+y+tangent.Y*forward+up.Y*height,
                    Z=root.Z+z+tangent.Z*forward+up.Z*height}
    if view then
        cam.bUsePawnControlRotation = false
        cam:K2_SetWorldLocationAndRotation(target,view,false,{},true)
    else
        if not cam.bUsePawnControlRotation or (s.frames==0 and cam.bAbsoluteRotation) then
            cam.bUsePawnControlRotation = true
            cam:K2_SetWorldLocationAndRotation(target,aim,false,{},true)
        else
            cam:K2_SetWorldLocation(target,false,{},true)
        end
    end
    if Config.LogZoom and s.frames == 8 then
        local v = pc.PlayerCameraManager:GetCameraLocation()
        local dx,dy = v.X-h.X,v.Y-h.Y
        log(("Camera relative to %s: horizontal %.1f cm, vertical %+.1f cm, pitch limits %.1f/%.1f"):format(
            hasHead and "head" or "fallback",
            math.sqrt(dx*dx+dy*dy),v.Z-h.Z,pc.ViewPitchMin,pc.PlayerCameraManager.ViewPitchMin))
    end
    return true
end

local function enter(pc,pawn,person,cam,ride)
    local capsule,parent = pawn.CapsuleComponent,cam.AttachParent
    if not valid(capsule) or not valid(parent) or cam.bAbsoluteLocation then return false end
    local loc,rot = cam.RelativeLocation,cam.RelativeRotation
    local s = {pc=id(pc),pawn=id(pawn),person=id(person),mounted=ride,mgr=id(pc.PlayerCameraManager),
        cam=id(cam),parent=id(parent),socket=cam.AttachSocketName:ToString(),control=cam.bUsePawnControlRotation,
        loc={X=loc.X,Y=loc.Y,Z=loc.Z},rot={Pitch=rot.Pitch,Yaw=rot.Yaw,Roll=rot.Roll},saved={},frames=0}
    -- A newly spawned camera can be visible before it can be attached.
    -- Commit the session only once the capsule actually owns the camera.
    if not attach(cam,capsule,"None") then return false end
    active = s
    remember(s)
    -- Keep following capsule translation but isolate the view from any
    -- body turn that happens later in the character movement tick.
    if not ride and Config.Strafe and not cam.bAbsoluteRotation then
        save(s,cam,"absoluteYaw",1)
        cam:SetAbsolute(cam.bAbsoluteLocation,true,cam.bAbsoluteScale)
    end
    cam.bUsePawnControlRotation = true
    if not position(s,pc,pawn,person,cam) then leave(pc,"waiting for rider pose") return false end
    appearance(s,person,false)
    optional("stamina HUD",pinGauge,s,person,pc,cam)
    saveChanges(s)
    if Config.LogZoom then log(ride and "First person on familiar" or "First person on foot") end
    return true
end

-- CurrentCameraOverlapType can stay set indefinitely after a switch.
-- Use actual playback for a skill camera that keeps the player as view target.
local function skillPlaying(cc)
    if not valid(cc) then return false end
    local container = cc.SkillCamContainer
    local ref = container and container.SkillCamSeqeuence -- spelling in DS
    local actor = ref and ref:Get()
    local player = valid(actor) and actor.SequencePlayer
    return valid(player) and player:IsPlaying()
end

-- Alt can disable look before the cursor appears, or consume key events
-- once the UI has focus. Ignore wheel input until gameplay has it again.
local leftAlt,rightAlt
local function altHeld(pc)
    if not leftAlt then
        leftAlt,rightAlt = {KeyName=FName("LeftAlt")},{KeyName=FName("RightAlt")}
    end
    return pc:IsInputKeyDown(leftAlt) or pc:IsInputKeyDown(rightAlt)
end

local function cursorMode(pc)
    if pc.bShowMouseCursor then return true end
    if not active then return false end
    local ok,held = pcall(altHeld,pc)
    return ok and held
end

local function blocked(pc,pawn,person,cam,view,cc,cursor)
    if cursor then
        if not active and not thirdFOV then return "cursor visible" end
    elseif pc:IsLookInputIgnored() then return "look disabled" end
    if id(view) ~= id(pawn) and id(view) ~= id(person) then return "other view target" end
    local mgr = pc.PlayerCameraManager
    if not valid(mgr) then return "no camera manager" end
    if mgr.CurrentCameraType == 2 then return "cinematic" end
    if mgr.CurrentCameraOverlapType == 2 then
        local ok,playing = pcall(skillPlaying,cc)
        if ok and playing then return "skill sequence playing" end
    end
    if valid(cc) and liveActor(cc.CurrentCharacter) and id(cc.CurrentCharacter) ~= id(pawn)
        and id(cc.CurrentCharacter) ~= id(person) then return "other camera target" end
    if not valid(cam) then return "no player camera" end
    if UE.GetGameplayStatics():IsGamePaused(pc) then return "paused" end
end

-- The controller steps through its own list of distances. Only use
-- presets expressed in the current spring arm's range. Other builds
-- or missing preset data fall back to the ordinary minimum distance.
local function closestPadStep(cc,ride,minimum,maximum)
    local cls=valid(cc) and cc.CameraMoveV2_BP
    if not valid(cls) then return end
    local cdo=cls:GetCDO()
    local lib=valid(cdo) and cdo.Library
    if not lib then return end
    local levels
    if ride then levels=lib.GamePadCameraZoomInOutValues_Vehicle
    else levels=lib.GamePadCameraZoomInOutValues end
    if not levels then return end
    local n=levels:GetArrayNum()
    if n<2 or n>64 then return end
    local near,far=maximum,minimum
    for i=1,n do
        local v=levels[i]
        if type(v)~="number" or v<minimum-0.5 or v>maximum+0.5 then return end
        near,far=math.min(near,v),math.max(far,v)
    end
    if far>near+0.5 then return near end
end

local padKeys
local pad={}
local function padDirection(pc)
    if not padKeys then
        local function key(name) return {KeyName=FName(name)} end
        padKeys={left=key("Gamepad_DPad_Left"),y=key("Gamepad_RightY"),
            up=key("Gamepad_RightStick_Up"),down=key("Gamepad_RightStick_Down")}
    end
    if not pc:IsInputKeyDown(padKeys.left) then return 0 end
    -- Prefer explicit directions if the device provides them. Otherwise
    -- use the analog axis with separate engage and release thresholds.
    if pc:IsInputKeyDown(padKeys.up) then return 1 end
    if pc:IsInputKeyDown(padKeys.down) then return -1 end
    local y=pc:GetInputAnalogKeyState(padKeys.y) or 0
    if y>=0.55 or (pad.dir==1 and y>=0.32) then return 1 end
    if y<=-0.55 or (pad.dir==-1 and y<=-0.32) then return -1 end
    return 0
end

local function controllerStep(pc,cc,ride,minimum,maximum,requested,atMin)
    local dir=padDirection(pc)
    local fresh=dir~=pad.dir
    local last=pad.distance
    pad.dir,pad.distance=dir,requested
    if fresh or dir~=1 then pad.hold=0 end
    if dir<=0 then return dir end
    if active or maximum<=minimum or minimum<0 or requested<0 then return 0 end
    if fresh or pad.minimum~=minimum or pad.maximum~=maximum then
        pad.minimum,pad.maximum=minimum,maximum
        local ok,step=pcall(closestPadStep,cc,ride,minimum,maximum)
        pad.step=ok and step or nil
    end
    if not atMin and not (pad.step and math.abs(requested-pad.step)<=0.5) then
        pad.hold=0
        return 0
    end
    -- A new push at the closest distance is the extra zoom step. A stick
    -- already held up must stay there briefly after reaching that distance.
    if fresh and last and math.abs(last-requested)<=0.5 then return 1 end
    local dt=UE.GetGameplayStatics():GetWorldDeltaSeconds(pc)
    pad.hold=pad.hold+math.max(0,math.min(0.05,dt))
    if pad.hold>=0.25 then return 1 end
    return 0
end

local budget,unavailable = 0,nil
local function tick()
    local pc = controller()
    if not valid(pc) or (owner and owner ~= id(pc)) then
        pad={}
        wanted,previous,owner = false,nil,nil
        leave(pc,"controller changed")
        return
    end
    owner = id(pc)
    local pawn = pc.Pawn
    if not liveActor(pawn) then
        pad={}
        previous = nil
        leave(pc,"between characters")
        return
    end
    local cursor = cursorMode(pc)
    if active then
        if cursor then active.cursorGrace = 3
        elseif (active.cursorGrace or 0) > 0 then
            active.cursorGrace = active.cursorGrace - 1
            cursor = pc:IsLookInputIgnored()
        end
        active.cursor = cursor
    end
    local amount = cursor and 0 or wheel(pc)
    local source="wheel"
    local cc = pc.CameraControllerComponent
    local view = pc:GetViewTarget()
    -- Some handovers change the camera target before possession catches up.
    if id(view) ~= id(pawn) and mounted(view) and id(view.Rider)==id(pawn) then
        pawn = view
    elseif valid(cc) and liveActor(cc.CurrentCharacter) and id(cc.CurrentCharacter) ~= id(pawn) and mounted(cc.CurrentCharacter)
        and id(cc.CurrentCharacter.Rider)==id(pawn) then
        pawn = cc.CurrentCharacter
    end
    local ride = mounted(pawn)
    local person = pawn
    if ride then person = pawn.Rider end
    if active and (id(pawn)~=active.pawn or id(person)~=active.person or id(pc.PlayerCameraManager)~=active.mgr) then
        leave(pc,"switching")
    end
    if not liveActor(pawn) or not liveActor(person) or class(person.CharacterMovement) ~= "DsPCMovementComponent"
        or not valid(person.CapsuleComponent) or not valid(pawn.SpringArmComponent) then
        if Config.LogZoom and amount ~= 0 and unavailable ~= id(pawn) then
            unavailable = id(pawn)
            log(("Waiting for player, movement=%s rider=%s"):format(
                class(pawn.CharacterMovement),ride and class(person) or "none"))
        end
        pad={}
        previous = nil
        if amount < 0 and not pc.bShowMouseCursor then wanted = false end
        leave(pc,"waiting for player")
        return
    end

    unavailable = nil
    local data,addr = pawn.SpringArmData,id(pawn)
    local minimum,requested = data.CameraLagMinDistance,data.BeforeCameraLagDistance
    if lastPawn ~= addr then
        lastPawn,budget,previous = addr,0,nil
        pad={}
        if Config.LogZoom then
            log(("%s zoom %.1f to %.1f, requested %.1f"):format(
                ride and "Familiar" or "On foot",minimum,data.CameraLagMaxDistance,requested))
        end
    end
    local atMin = minimum >= 0 and data.CameraLagMaxDistance > minimum
        and requested >= 0 and math.abs(requested-minimum) <= 0.5
    local ready = atMin and previous == addr
    previous = atMin and addr or nil
    if cursor or amount~=0 then
        pad={}
    else
        local ok,step=pcall(controllerStep,pc,cc,ride,minimum,data.CameraLagMaxDistance,requested,atMin)
        if ok and step~=0 then
            amount,source,ready=step,"gamepad",step>0
        elseif not ok then
            pad={}
            if not warnings.gamepad then log("Controller zoom unavailable: "..tostring(step)) warnings.gamepad=true end
        end
    end
    -- Check menu and camera ownership throughout a pending stick hold.
    if not wanted and not active and amount==0 and pad.dir~=1 and not thirdFOV then return end
    local cam = pawn.CameraComponent
    local reason = blocked(pc,pawn,person,cam,view,cc,cursor)
    if Config.LogZoom and amount ~= 0 and (budget < 3 or (budget < 6 and ready and not active)) then
        budget = budget+1
        log(("%s=%g requested=%.1f min=%.1f %s"):format(
            source,amount,requested,minimum,reason or (ready and "at limit" or "zoom")))
    end
    if reason then
        pad={}
        if source=="wheel" and amount < 0 and not pc.bShowMouseCursor and not pc:IsLookInputIgnored() then wanted=false end
        previous = nil
        leave(pc,reason)
        return
    end
    if amount < 0 then
        wanted,previous = false,nil
        leave(pc,"zoom out")
        return pc
    end
    if active and (id(cam)~=active.cam or id(cam.AttachParent)~=id(pawn.CapsuleComponent)) then
        leave(pc,"camera changed")
        return
    end
    if active then
        active.frames = active.frames+1
        if not position(active,pc,pawn,person,cam) then leave(pc,"pose unavailable") return end
        if active.frames % 30 == 0 then optional("stamina HUD",pinGauge,active,person,pc,cam) end
        if active.frames % 45 == 0 then
            optional("character refresh",appearance,active,person,false)
        end
        saveChanges(active)
    elseif not cursor and (wanted or (amount > 0 and ready)) then
        wanted=true
        enter(pc,pawn,person,cam,ride)
    end
    return pc
end

local reload, errors, retry = true, 0, 0
LoopInGameThreadAfterFrames(1, function()
    if retry > 0 then retry = retry - 1 return end
    local ok, err = pcall(function()
        if reload then
            reload = false
            recover()
            optional("recover FOV",recoverFOV)
            optional("restore FOV",fieldOfView,nil,nil)
            if active then leave(controller(), "Lua reload") end
        end
        local pc = tick()
        local target = thirdFOV
        if active then target = firstFOV end
        optional("camera FOV",fieldOfView,pc,target)
    end)
    if not ok then
        pad={}
        optional("restore FOV",fieldOfView,nil,nil)
        wanted, previous, retry = false, nil, 60
        errors = errors + 1
        if errors <= 5 then log("Error: " .. tostring(err)) end
        if active then
            local restored, why = pcall(function() leave(controller(), "error recovery") end)
            if not restored and errors <= 5 then log("Restore failed: " .. tostring(why)) end
        end
    end
end)
if Config.LogZoom then log("v" .. VERSION .. " loaded") end
