local frameSeconds=1/100
-- Run from project root with Lua 5.4. UE calls are simulated.
local script = "mod/DS/Binaries/Win64/ue4ss/Mods/FirstPersonPOV/Scripts/main.lua"
local objects, callbacks, shared, fields = {}, {}, {}, {}
-- The mod must load without registering any keys.
function RegisterKeyBind() error("Unexpected keybind") end

local function obj(class, t)
    t = t or {}
    objects[class] = objects[class] or {}
    table.insert(objects[class],t)
    fields[#fields+1]=t
    local n = #fields+10000000
    function t:GetAddress() return n end
    function t:IsBeingDestroyed() return self.destroying==true end
    function t:IsValid() return not self.dead end
    function t:GetClass() return {GetFName=function() return FName(class) end} end
    return t
end
local hudClass=obj("Class")
function StaticFindObject(name)
    if name=="/Script/Engine.Default__SubsystemBlueprintLibrary" or name=="/Script/EnhancedInput.EnhancedInputLocalPlayerSubsystem" then return nil end
    if name=="/Script/DSClient.DVehicleInfoWidgetComponent" then return hudClass end
    return name
end
function FindAllOf(c) return objects[c] end
function FName(s) return {ToString=function() return s end} end
local function arr(...)
    local a = {...}
    function a:GetArrayNum() return #self end
    function a:Empty() for i=#self,1,-1 do self[i]=nil end end
    return a
end
local function mesh(z,asset)
    local m=obj("Mesh",{head={X=150,Y=220,Z=z},name=asset or "ch_Theresia_Mesh_Body"})
    local k=math.sqrt(0.5)
    m.chain={{X=0,Y=0,Z=0,W=1},{X=k,Y=0,Z=k,W=0}}
    m.socket={Yaw=0,Pitch=90,Roll=-90}
    function m:GetNumBones() return 0 end
    function m:GetBoneIndex(n)
        if n:ToString()=="head" then return self.noHead and -1 or #self.chain-1 end
        return tonumber(n:ToString())
    end
    function m:GetParentBone(n) return FName(tostring(self:GetBoneIndex(n)-1)) end
    function m:GetRefPoseTransform(i) return {Rotation=self.chain[i+1]} end
    m.worldRotation={Yaw=-90,Pitch=0,Roll=0}
    function m:K2_GetComponentRotation() return self.worldRotation end
    function m:GetSocketRotation(n) assert(n:ToString()=="head") return self.socket end
    function m:GetSocketLocation(n) assert(self:GetBoneIndex(n)>=0) return self.head end
    function m:IsBoneHiddenByName(n) return self.hidden end
    function m:HideBoneByName(n,op) assert(op==0) self.hidden=true end
    function m:UnHideBoneByName(n) self.hidden=false end
    function m:GetSkeletalMeshAsset() return self end
    function m:GetFName() return FName(self.name) end
    function m:SetHiddenInGame(v,propagate) assert(not propagate) self.bHiddenInGame=v end
    m.CastShadow,m.bCastHiddenShadow=false,false
    m.bOwnerNoSee=false
    function m:SetOwnerNoSee(v) self.bOwnerNoSee=v end
    function m:SetCastShadow(v) self.CastShadow=v end
    function m:SetCastHiddenShadow(v) self.bCastHiddenShadow=v end
    m.mat=obj("MaterialInstanceDynamic",{OpactyMaskDistance=80,OpacityMinValue=0.1,
        UseMaskedCamera_Depth=1,UseMaskedCamera_Angle=0})
    function m.mat:K2_GetScalarParameterValue(k) return self[k:ToString()] or 0 end
    function m.mat:SetScalarParameterValue(k,v) self[k:ToString()]=v end
    function m:GetMaterial(i) assert(i==0) return self.mat end
    function m:GetNumMaterials() return 1 end
    return m
end
local function character(rider)
    local cap = obj("SceneComponent",{half=90, GetScaledCapsuleHalfHeight=function(self) return self.half end})
    local arm = obj("SceneComponent",{TargetArmLength=350})
    local cam = obj("DsCameraComponent",{AttachParent=arm,AttachSocketName=FName("SpringEndpoint"),
        RelativeLocation={X=1,Y=-2,Z=3},RelativeRotation={Pitch=4,Yaw=5,Roll=6},
        bUsePawnControlRotation=false, FieldOfView=80})
    cam.bAbsoluteLocation,cam.bAbsoluteRotation,cam.bAbsoluteScale=false,false,false
    function cam:SetAbsolute(l,r,s)
        self.bAbsoluteLocation,self.bAbsoluteRotation,self.bAbsoluteScale=l,r,s
    end
    function cam:SetFieldOfView(v) self.FieldOfView=v end
    function cam:K2_AttachToComponent(p,s,x,y,z,weld)
        assert(x==0 and y==0 and z==0 and weld==false)
        if self.refuse then return false end
        self.AttachParent, self.AttachSocketName=p,s
        return true
    end
    function cam:K2_SetRelativeLocationAndRotation(l,r,sweep,out,tele)
        assert(not sweep and out and tele)
        self.RelativeLocation,self.RelativeRotation=l,r
        if self.fail then self.fail=false error("test failure") end
    end
    function cap:K2_GetComponentLocation() return {X=150,Y=220,Z=100} end
    function cam:K2_SetWorldLocation(v,sweep,out,tele)
        assert(not sweep and out and tele)
        self.world=v
        if self.fail then self.fail=false error("injected camera failure") end
    end
    function cam:K2_SetWorldLocationAndRotation(v,r,sweep,out,tele)
        assert(not sweep and out and tele)
        if self.fail then self.fail=false error("injected camera failure") end
        self.world,self.angles=v,r
    end
    local weapon = obj("DsWeaponActor",{SkeletalMeshComponent=mesh(120)})
    local p=obj(rider and "DsVehicleCharacter" or "DsPlayerCharacter",{
        CharacterMovement=obj(rider and "DVehicleMovementComponent" or "DsPCMovementComponent"),
        SpringArmData={CameraLagMinDistance=rider and 250 or 200,CameraLagMaxDistance=600,BeforeCameraLagDistance=350},
        CapsuleComponent=cap, CameraComponent=cam, SpringArmComponent=arm, Rider=rider,
        Mesh=mesh(rider and 240 or 160),face=mesh(160,"ch_Batz_Head"),weapon=weapon,
        CharacterWeaponMap={ForEach=function(_,fn) fn(0,{get=function() return weapon end}) end}})
    local widget=obj("DVehicleInfoWidget",{GaugeDistance=175,AddGaugePos=-170,MinScale=1.1,MaxScale=1.75,
        StaminaProgress={Progress=0.45},WidgetOwner=p})
    local hud=obj("DVehicleInfoWidgetComponent",{AttachParent=cap,AttachSocketName=FName("Gauge"),
        RelativeLocation={X=1,Y=-58,Z=32},PlayerCharacter=p,VehicleInfoWidget=widget,Space=1,
        bAbsoluteLocation=false,bAbsoluteRotation=false,bAbsoluteScale=false})
    hud.K2_AttachToComponent,hud.SetAbsolute=cam.K2_AttachToComponent,cam.SetAbsolute
    function hud:K2_SetRelativeLocation(l,sweep,out,tele) self.RelativeLocation=l end
    function hud:GetWidgetSpace() return self.Space end
    function hud:SetWidgetSpace(v) self.Space=v end
    function p:GetComponentByClass(c) assert(c==hudClass) return self.hud end
    p.hud=hud
    p.facing,p.turns={Pitch=2,Yaw=0,Roll=-3},0
    function p:K2_GetActorRotation() return self.facing end
    function p:K2_SetActorRotation(v,tele)
        assert(not tele and v.Pitch==self.facing.Pitch and v.Roll==self.facing.Roll)
        local d=v.Yaw-self.facing.Yaw
        self.facing,self.turns=v,self.turns+1
        self.Mesh.worldRotation.Yaw=self.Mesh.worldRotation.Yaw+d
        self.Mesh.socket.Yaw=self.Mesh.socket.Yaw+d
        return true
    end
    function p:GetCurrentMontage() return self.montage end
    function p:IsPlayingRootMotion() return self.rootMotion end
    local move=p.CharacterMovement
    p.bUseControllerRotationYaw=false
    move.bOrientRotationToMovement,move.bUseControllerDesiredRotation=true,true
    move.RotationRate={Yaw=640,Pitch=0,Roll=0}
    move.WalkRotationRate={Yaw=720,Pitch=1,Roll=2}
    move.MovementMode,move.Velocity=1,{X=0,Y=0,Z=0}
    function move:GetCurrentAcceleration() return {X=self.accel or 0,Y=0,Z=0} end
    p.anim=obj("AnimInstance")
    function p.anim:IsAnyMontagePlaying() return self.playing end
    function p.Mesh:GetAnimInstance() return p.anim end
    function p:K2_GetComponentsByClass(c)
        assert(c=="/Script/Engine.SkeletalMeshComponent")
        return {{get=function() return self.Mesh end},{get=function() return self.face end}}
    end
    function p:K2_GetActorLocation() return self.CapsuleComponent:K2_GetComponentLocation() end
    return p
end
local original, added = obj("Other"), obj("Other")
local pawn=character()
local mgr=obj("DsPlayerCameraManager",{ViewPitchMin=-70,CurrentCameraType=1, CurrentCameraOverlapType=0})
function pawn:K2_GetActorLocation() return {X=150,Y=220,Z=100} end
-- Simulate DragonSword's camera manager using its own 95-degree POV
-- even when the camera component has a different setting.
mgr.CameraCachePrivate={POV={FOV=95}}
function mgr:GetFOVAngle()
    return self.lock and self.lock>0 and self.lock or self.CameraCachePrivate.POV.FOV
end
function mgr:GetCameraRotation() return pawn.CameraComponent.angles or {Pitch=0,Yaw=0,Roll=0} end
function mgr:GetCameraLocation() return {X=150,Y=220,Z=160} end
local pc=obj("DsPlayerController",{ViewPitchMin=-45,Pawn=pawn, HiddenActors=arr(original),
    PlayerCameraManager=mgr,CameraControllerComponent=obj("CC",{CurrentCharacter=pawn})})
function pc:FOV(n) self.PlayerCameraManager.lock=n end
local layout=obj("Layout")
function layout:GetViewportSize(p) assert(p==pc) return {X=1920,Y=1080} end
local originalFind=StaticFindObject
function StaticFindObject(name)
    if name=="/Script/UMG.Default__WidgetLayoutLibrary" then return layout end
    return originalFind(name)
end
function pc:DeprojectScreenPositionToWorld(x,y,pos,dir)
    assert(y==540)
    local a=math.rad(self.PlayerCameraManager:GetFOVAngle())*(x/1920-0.5)
    dir.X,dir.Y,dir.Z=math.cos(a),math.sin(a),0
    return true
end
pc.StaminaComponent=obj("Stamina",{CurActionStateType=1})
function pc:IsMoveInputIgnored() return self.ignoreMove end
local yawWrites=0
function pc:SetControlRotation(r)
    assert(r.Pitch==(self.pitch or 0) and r.Roll==0)
    self.yaw=r.Yaw
    yawWrites=yawWrites+1
end
function pc:GetControlRotation() return {Yaw=self.yaw or 0,Pitch=self.pitch or 0,Roll=0} end
function pc:GetViewTarget() return self.target or self.Pawn end
function pc:IsInputKeyDown(k) return self.alt==k.KeyName:ToString() end
function pc:IsLookInputIgnored() return self.ignore end
function pc:GetInputAnalogKeyState(k) assert(k.KeyName:ToString()=="MouseWheelAxis") return self.axis end
function pc:WasInputKeyJustPressed(k) return k.KeyName:ToString()==self.button end
local localPlayer=obj("LocalPlayer",{PlayerController=pc})
local viewport=obj("Viewport",{GameInstance=obj("GameInstance",{LocalPlayers=arr(localPlayer)})})
package.preload.UEHelpers=function()
    return {GetGameViewportClient=function() return viewport end,
        GetGameplayStatics=function() return {GetWorldDeltaSeconds=function() return frameSeconds end,IsGamePaused=function(_,p) return p.paused end} end}
end
ModRef={SetSharedVariable=function(_,k,v) shared[k]=v end,GetSharedVariable=function(_,k) return shared[k] end}
function LoopInGameThreadAfterFrames(n, f) assert(n==1) callbacks[1]=f end
local function frame(input, distance)
    if distance then pawn.SpringArmData.BeforeCameraLagDistance=distance end
    pc.axis=type(input)=="number" and input or 0
    pc.button=type(input)=="string" and input or ""
    callbacks[1]()
end
local function third(p)
    local cam=p.CameraComponent
    assert(cam.AttachParent==p.SpringArmComponent and cam.AttachSocketName:ToString()=="SpringEndpoint")
    assert(cam.RelativeLocation.X==1 and cam.RelativeLocation.Y==-2 and cam.RelativeLocation.Z==3)
    assert(cam.RelativeRotation.Pitch==4 and cam.RelativeRotation.Yaw==5 and cam.RelativeRotation.Roll==6)
    assert(not cam.bUsePawnControlRotation and cam.FieldOfView==80 and not cam.bAbsoluteRotation)
end
local function first(p,lookDown)
    lookDown=lookDown or 85
    local cam=p.CameraComponent
    local r=p.Rider or p
    assert(cam.AttachParent==p.CapsuleComponent and cam.bUsePawnControlRotation)
    local hud=r.hud
    assert(hud.AttachParent==cam and hud.RelativeLocation.X==200 and hud.RelativeLocation.Y==0)
    assert(hud.VehicleInfoWidget.GaugeDistance==0 and hud.VehicleInfoWidget.AddGaugePos==-210)
    assert(hud.VehicleInfoWidget.MinScale==1.5 and hud.VehicleInfoWidget.MaxScale==1.5)
    assert(hud.VehicleInfoWidget.StaminaProgress.Progress==0.45)
    assert(cam.bAbsoluteRotation==(not p.Rider))
    assert(not r.Mesh.hidden and r.face.bHiddenInGame)
    assert(r.face.CastShadow and r.face.bCastHiddenShadow and r.face.bOwnerNoSee)
    assert(r.Mesh.mat.OpacityMinValue==1 and r.weapon.SkeletalMeshComponent.mat.UseMaskedCamera_Depth==0)
    assert(mgr:GetFOVAngle()==110 and pc.ViewPitchMin==-lookDown and mgr.ViewPitchMin==-lookDown)
    assert(#pc.HiddenActors==1 and pc.HiddenActors[1]==original)
end
local function visible(p)
    local hud=p.hud
    assert(hud.AttachParent==p.CapsuleComponent and hud.AttachSocketName:ToString()=="Gauge")
    assert(hud.RelativeLocation.Y==-58 and hud.RelativeLocation.Z==32)
    assert(hud.VehicleInfoWidget.GaugeDistance==175 and hud.VehicleInfoWidget.AddGaugePos==-170)
    assert(hud.VehicleInfoWidget.MinScale==1.1 and hud.VehicleInfoWidget.MaxScale==1.75)
    assert(p.CharacterMovement.RotationRate.Yaw==640 and p.CharacterMovement.WalkRotationRate.Yaw==720)
    assert(not p.Mesh.hidden and not p.face.bHiddenInGame)
    assert(not p.face.CastShadow and not p.face.bCastHiddenShadow and not p.face.bOwnerNoSee)
    assert(not p.bUseControllerRotationYaw and p.CharacterMovement.bOrientRotationToMovement
        and p.CharacterMovement.bUseControllerDesiredRotation)
    assert(p.Mesh.mat.OpacityMinValue==0.1 and p.weapon.SkeletalMeshComponent.mat.UseMaskedCamera_Depth==1)
end
local function released(p)
    third(p)
    visible(p.Rider or p)
    assert(pc.ViewPitchMin==-45 and mgr.ViewPitchMin==-70)
end
local function enter()
    frame(0,pawn.SpringArmData.CameraLagMinDistance)
    frame(1)
    first(pawn)
end
local function switch(p)
    pawn=p
    pc.Pawn=p
    pc.CameraControllerComponent.CurrentCharacter=p
end
-- Exercise settings in memory without editing the installed script.
local file=assert(io.open(script,"rb"))
local originalSource=file:read("*a")
file:close()
-- Simulate UE4SS loading and reloading settings.txt from the script's
-- own mod folder, including malformed input and disabled HUD changes.
local realOpen=io.open
-- Keep the original camera expectations for legacy settings and reload tests.
local legacy="MovementFollow=100\nAnimationYawLimit=0\nHeadFollow=false\nFollowStrength=50\nIdleSway=0\nFollowSmoothing=0.035\nLogZoom=true\n"
local function configured(contents)
    contents=legacy..contents
    io.open=function(path,mode)
        assert(path=="sandbox/FirstPersonPOV/settings.txt" and mode=="r")
        return {lines=function() return contents:gmatch("[^\n]+") end,close=function() end}
    end
    assert(load(originalSource,"@sandbox/FirstPersonPOV/Scripts/main.lua"))()
    io.open=realOpen
end
local function reloadFollow(enabled,settings)
    configured("HeadFollow = "..tostring(enabled).."\n"..(settings or ""))
    frame(0,pawn.SpringArmData.CameraLagMinDistance)
    third(pawn)
    frame(1)
    assert(pawn.CameraComponent.AttachParent==pawn.CapsuleComponent)
end
configured("")

viewport.GameInstance.LocalPlayers=arr()
frame()
viewport.GameInstance.LocalPlayers=arr(localPlayer)
frame(0,350)
pawn.SpringArmComponent.TargetArmLength=25
frame(1,270)
third(pawn)
frame(1,200)
third(pawn)
for i=1,30 do frame() end
third(pawn)
frame("MouseScrollUp")
first(pawn)
assert(pawn.CameraComponent.world.Z==165 and pawn.CameraComponent.world.X==157)
assert(pawn.turns==0)
pc.yaw=90
pawn.Mesh.head.Z=172
for i=1,60 do frame() end
assert(math.abs(pawn.CameraComponent.world.Z-177)<0.001 and pawn.CameraComponent.world.Y==227)
first(pawn)
assert(pawn.turns==10 and pawn.facing.Yaw==90)
-- Block every movement mode that should own its own facing.
local cm=pawn.CharacterMovement
for _,case in ipairs({{cm,"MovementMode",3},{cm,"MovementMode",6},
    {pc.StaminaComponent,"CurActionStateType",26},
    {pawn.anim,"playing",true},
    {pawn,"rootMotion",true},{pc,"ignoreMove",true}}) do
    local obj,k,v=table.unpack(case)
    local orig=obj[k]
    obj[k]=v
    pc.yaw=pc.yaw+7
    frame()
    assert(pawn.turns==10 and cm.bOrientRotationToMovement and cm.bUseControllerDesiredRotation)
    obj[k]=orig
end
frame()
assert(pawn.turns==10) -- no queued rotation from attacks
pc.yaw=-75
frame()
assert(pawn.turns==11 and pawn.facing.Yaw==81)
pc.yaw=30
frame("MouseScrollDown",270)
for i=1,20 do pc.yaw=i*3 frame() end
assert(pawn.turns==11 and pawn.facing.Yaw==81) -- no writes in third person
pc.yaw=90
released(pawn)
enter()
-- Left, right, backwards and diagonals retain their native velocity and
-- face control yaw even when the game tries to turn the pawn per step.
local function strafing(p)
    assert(p.bUseControllerRotationYaw and not p.CharacterMovement.bOrientRotationToMovement
        and not p.CharacterMovement.bUseControllerDesiredRotation and p.facing.Yaw==pc.yaw)
end
assert(not cm.bOrientRotationToMovement and not pawn.bUseControllerRotationYaw)
cm.accel=100
frame()
strafing(pawn)
cm.accel=nil
pc.StaminaComponent.CurActionStateType=2
for _,v in ipairs({{-100,0},{100,0},{0,-100},{-70,-70}}) do
    cm.Velocity.X,cm.Velocity.Y=v[1],v[2]
    pawn.facing.Yaw=-40
    frame()
    strafing(pawn)
    assert(cm.Velocity.X==v[1] and cm.Velocity.Y==v[2])
end
-- Face the mouse even if sprint starts with the body pointing 180
-- degrees away. Keep all eight velocity directions intact.
pc.StaminaComponent.CurActionStateType=5
reloadFollow(true)
for i=0,7 do
    local angle=math.rad(i*45)
    local x,y=750*math.cos(angle),750*math.sin(angle)
    cm.Velocity.X,cm.Velocity.Y=x,y
    pawn.anim.playing=i%2==0
    pawn.facing.Yaw=-90
    cm.bOrientRotationToMovement=true
    cm.RotationRate.Yaw=1200
    frame()
    strafing(pawn)
    assert(cm.Velocity.X==x and cm.Velocity.Y==y and cm.RotationRate.Yaw==0)
    assert(not pawn.CameraComponent.bUsePawnControlRotation)
    assert(math.abs(pawn.CameraComponent.angles.Yaw-pc.yaw)<0.001)
end
reloadFollow(false)
pawn.rootMotion=true
frame()
assert(not pawn.bUseControllerRotationYaw and cm.bOrientRotationToMovement)
pawn.rootMotion=false
pc.StaminaComponent.CurActionStateType=4
frame()
assert(not pawn.bUseControllerRotationYaw and cm.bOrientRotationToMovement)
pc.StaminaComponent.CurActionStateType=5
frame()
strafing(pawn)
frame(-1)
released(pawn)
pawn.facing.Yaw=-90
frame()
assert(pawn.facing.Yaw==-90 and cm.bOrientRotationToMovement)
enter()
strafing(pawn)
for i=1,40 do
    cm.Velocity.X,cm.Velocity.Y=0,0
    pc.StaminaComponent.CurActionStateType=1
    frame()
    strafing(pawn)
    assert(cm.RotationRate.Yaw==0 and cm.WalkRotationRate.Yaw==0)
    assert(pawn.CameraComponent.bAbsoluteRotation and cm.WalkRotationRate.Roll==2)
    pc.StaminaComponent.CurActionStateType=2
    cm.Velocity[i<20 and "X" or "Y"]=i%2==0 and 100 or -100
    cm.RotationRate.Yaw=640
    frame()
    strafing(pawn)
    assert(cm.RotationRate.Yaw==0)
end
pawn.anim.playing=true
frame()
assert(cm.RotationRate.Yaw==640 and cm.WalkRotationRate.Yaw==720)
assert(not pawn.bUseControllerRotationYaw and cm.bOrientRotationToMovement)
pawn.anim.playing=false
frame()
strafing(pawn)
configured("")
frame()
released(pawn)
enter()
strafing(pawn)
local old=pawn
switch(character())
frame()
third(old)
visible(old)
first(pawn)
strafing(pawn)
pc.StaminaComponent.CurActionStateType=1
local rider=pawn
rider.Mesh.head.Z=315
local familiar=character(rider)
switch(familiar)
frame()
first(familiar)
assert(not familiar.Mesh.hidden and familiar.CameraComponent.world.Z==320)
pc.yaw=120 frame() pc.yaw=90 frame()
assert(familiar.turns==0 and rider.turns==1)
assert(rider.CharacterMovement.bOrientRotationToMovement and familiar.CharacterMovement.bOrientRotationToMovement)
frame(-1)
released(familiar)
familiar.Rider=nil
frame(1,250)
third(familiar)
familiar.Rider=rider
frame(1,250)
third(familiar)
frame("MouseScrollUp")
first(familiar)
local nextRider=character()
familiar.Rider=nextRider
frame()
visible(rider)
first(familiar)
switch(nextRider)
frame()
first(pawn)
third(familiar)
-- The view can use the familiar before possession changes.
pc.CameraControllerComponent.CurrentCharacter=familiar
frame()
first(familiar)
third(nextRider)
pc.CameraControllerComponent.CurrentCharacter=nextRider
frame()
first(nextRider)
third(familiar)
local saved=pawn
switch(nil)
frame()
released(saved)
switch(character())
frame()
first(pawn)
for _,pair in ipairs({{pc,"ignore",true},{pc,"paused",true},
                      {pc,"target",added},{mgr,"CurrentCameraType",2}}) do
    local o,k,v=table.unpack(pair)
    local save=o[k]
    o[k]=v
    frame()
    released(pawn)
    frame(1)
    released(pawn)
    o[k]=save
    frame()
    first(pawn)
end
-- Outgoing team actors stay alive but reject attachment during teardown.
do
    pawn.CameraComponent.refuse,pawn.hud.refuse=true,true
    switch(character())
    frame()
    first(pawn)
    pawn.bActorIsBeingDestroyed=true
    switch(character())
    pawn.CameraComponent.refuse=true
    frame()
    third(pawn)
    frame()
    pawn.CameraComponent.refuse=false
    frame()
    first(pawn)
    pawn.CameraComponent.destroying=true
    switch(character())
    pawn.CameraComponent.refuse=true
    frame()
    frame(-1)
    pawn.CameraComponent.refuse=false
    frame()
    released(pawn)
    enter()
end
print("PASS: team replacement, refused attachments, immediate retry and cancellation")
-- Replay the persistent camera overlap observed after switching and reloading.
local seq=obj("SequencePlayer",{playing=false})
function seq:IsPlaying() return self.playing end
local sequence=obj("LevelSequenceActor",{SequencePlayer=seq})
pc.CameraControllerComponent.SkillCamContainer={SkillCamSeqeuence={Get=function() return sequence end}}
for _,overlap in ipairs({1,2}) do
    mgr.CurrentCameraOverlapType=overlap
    configured("")
    pawn.SpringArmData.CameraLagMinDistance=50
    frame(0,195.6)
    released(pawn)
    for _,dist in ipairs({165.6,162.2,160,50}) do frame(1,dist) released(pawn) end
    frame(1,50)
    first(pawn)
    if overlap==2 then
        seq.playing=true
        frame()
        released(pawn)
        frame(1)
        released(pawn)
        seq.playing=false
        frame()
        first(pawn)
    end
    frame(-1)
    released(pawn)
end
mgr.CurrentCameraOverlapType=0
pawn.SpringArmData.CameraLagMinDistance=200
enter()
localPlayer.PlayerController=nil
frame()
released(pawn)
localPlayer.PlayerController=pc
frame()
released(pawn)
enter()
for _,key in ipairs({"LeftAlt","RightAlt"}) do
    pc.alt,pc.ignore=key,true
    frame()
    first(pawn)
    pc.bShowMouseCursor=true
    pc.alt=nil
    frame(-1)
    first(pawn)
    assert(pawn.CharacterMovement.bOrientRotationToMovement)
    pc.bShowMouseCursor=false
    frame()
    first(pawn)
    pc.ignore=false
    frame()
end
pc.bShowMouseCursor=true
pc.paused=true
frame()
released(pawn)
pc.paused=false
pc.bShowMouseCursor=false
frame()
first(pawn)
frame(-1)
released(pawn)
switch(character())
frame()
third(pawn)
pawn.Mesh.hidden=true
pawn.face.bHiddenInGame=true
frame(0,200)
frame(1)
assert(pawn.Mesh.hidden and not pawn.face.bCastHiddenShadow)
frame(-1)
assert(pawn.Mesh.hidden and pawn.face.bHiddenInGame)
pawn.Mesh.hidden,pawn.face.bHiddenInGame=false,false
-- A hair-only mesh cannot replace a head. A late-loading separate
-- head must unhide the leader bone and restore its own original flags.
pawn.face.name="ch_Hair"
pawn.face.CastShadow=true
frame(0,200)
frame(1)
assert(pawn.Mesh.hidden and pawn.face.bHiddenInGame and pawn.face.bCastHiddenShadow)
pawn.face.name="costume_018"
pawn.MeshHeadAssetPath={AssetPath={AssetName=FName("costume_018")}}
for i=1,45 do frame() end
first(pawn)
frame(-1)
assert(pawn.face.CastShadow and not pawn.face.bCastHiddenShadow and not pawn.face.bHiddenInGame)
pawn.face.CastShadow=false
pawn.MeshHeadAssetPath=nil
pawn.CharacterRenderComponent=obj("Render",{MIDCharacterMap={
    ForEach=function(_,fn)
        fn({get=function() return 1 end},{get=function() return {SkeletalMeshComponent=pawn.face} end})
    end
}})
enter()
frame(-1)
released(pawn)
pawn.Mesh.noHead=true
frame(0,200)
frame(1)
assert(pawn.CameraComponent.world.Z==172.5)
frame(-1)
released(pawn)
pawn.Mesh.noHead=false
frame(0,200)
pawn.CameraComponent.fail=true
frame(1)
released(pawn)
for i=1,62 do frame() end
enter()
frame(-1)
released(pawn)
-- Even a previously wider camera limit must be capped and restored.
mgr.ViewPitchMin=-89
enter()
pc.pitch=275 -- -85 wrapped by UE
frame()
assert(math.abs(pawn.CameraComponent.world.Y-231)<0.001)
pc.pitch=0
reloadFollow(true)
frame()
local function close(a,b) assert(math.abs(a-b)<0.001,tostring(a).." expected "..tostring(b)) end
local function tracking(y,p,r)
    local cam=pawn.CameraComponent
    assert(not cam.bUsePawnControlRotation)
    close(cam.angles.Yaw,y)
    close(cam.angles.Pitch,p)
    close(cam.angles.Roll,r)
end
-- Mouse input should take full effect in a single frame, without smoothing.
tracking(90,0,0)
pc.yaw,pc.pitch=-129,338
frame()
tracking(-129,-22,0)
-- Turning the whole body by 110 degrees must leave that view alone.
pawn.Mesh.worldRotation.Yaw=20
pawn.Mesh.socket.Yaw=110
frame()
tracking(-129,-22,0)
pc.yaw,pc.pitch=0,0
-- The following socket poses represent a skeleton with a tilted head reference.
local function checkRig(chain,socket,expected)
    local old=pawn
    switch(character())
    pawn.Mesh.chain,pawn.Mesh.socket=chain,socket
    frame()
    third(old)
    visible(old)
    tracking(expected.Yaw/2,math.max(-85,expected.Pitch/2),expected.Roll/2)
end
local k=math.sqrt(0.5)
local rig={{X=k,Y=0,Z=k,W=0},{X=0,Y=0,Z=-0.04186313,W=0.99912336}}
checkRig(rig,{Yaw=69.38904,Pitch=54.942313,Roll=-59.090046},{Yaw=35,Pitch=-25,Roll=19})
-- The animated turn, nod and roll are added to free look. The game keeps
-- its own aim. Holding the pose never accumulates a second copy of the offset.
pc.yaw,pc.pitch=165,345
frame()
tracking(-177.5,-27.5,9.5)
pawn.Mesh.worldRotation.Yaw=35
pawn.Mesh.socket.Yaw=69.38904+125
for i=1,50 do frame() tracking(-177.5,-27.5,9.5) end
assert(pc.yaw==165 and pc.pitch==345)
pc.yaw,pc.pitch=-85,298
frame()
tracking(-67.5,-74.5,9.5)
pc.yaw,pc.pitch=0,0
checkRig(rig,{Yaw=-66.93035,Pitch=-1.038777,Roll=-91.3674},{Yaw=-47,Pitch=-86,Roll=-20})
checkRig(rig,{Yaw=60.890597,Pitch=69.566994,Roll=148.758688},{Yaw=179,Pitch=15,Roll=-18})
pawn.Mesh.socket.Yaw=62.890597
local last=89.5
for i=1,48 do
    frame()
    local y=pawn.CameraComponent.angles.Yaw
    assert(math.abs(y-last)<5.401)
    last=y
end
tracking(-89.5,7.5,-9)
-- Idle facing follows control yaw even with a large animated offset.
pc.yaw=-6
frame()
close(pawn.facing.Yaw,-6)
tracking(-95.5,7.5,-9)
pc.yaw=0
frame()
-- extra rig fixtures
pc.yaw,pc.pitch=73,-18
local player=pawn
switch(character(player))
frame()
assert(not pawn.CameraComponent.bUsePawnControlRotation)
local ridingX=pawn.CameraComponent.angles.Yaw
pc.yaw=99
frame()
close((pawn.CameraComponent.angles.Yaw-ridingX+180)%360-180,26)
player.Mesh.noHead=true
frame()
assert(pawn.CameraComponent.bUsePawnControlRotation)
player.Mesh.noHead=false
frame()
assert(not pawn.CameraComponent.bUsePawnControlRotation)
reloadFollow(false)
frame()
first(pawn)
assert(pawn.CameraComponent.bUsePawnControlRotation)
reloadFollow(true)
frame()
frame(-1)
third(pawn)
visible(player)
assert(mgr.ViewPitchMin==-89)
for _,percent in ipairs({0,25,75,100}) do
    configured("HeadFollow=true\nFollowStrength="..percent.."\nTurnWhileIdle=false")

    switch(character())
    pawn.Mesh.chain=rig
    pawn.Mesh.socket={Yaw=69.38904,Pitch=54.942313,Roll=-59.090046}
    pc.yaw,pc.pitch=10,-3
    frame(0,200)
    frame(1)

    pc.yaw=40
    frame()
    if percent==0 then first(pawn)
    else tracking(40+35*percent/100,-3-25*percent/100,19*percent/100) end
    assert(pawn.turns==0)
    frame(-1)
    third(pawn)
end
-- Separate FOV values, nonstandard starting FOV, menu and reload handoff.
local function settings(first,third)
    local source=originalSource:gsub("FirstPersonFOV = 110,","FirstPersonFOV = "..first..",")
                               :gsub("ThirdPersonFOV = 0,","ThirdPersonFOV = "..third..",")
    assert(load(source))()
end
mgr.ViewPitchMin=-70
settings(105,88)
switch(character())
local cam=pawn.CameraComponent
cam.FieldOfView=73
frame(0,200)
assert(mgr:GetFOVAngle()==88 and pawn.CharacterMovement.bOrientRotationToMovement)
frame(1)
assert(mgr:GetFOVAngle()==105)
pc.bShowMouseCursor=true
frame(-1)
assert(mgr:GetFOVAngle()==105)
pc.bShowMouseCursor=false
frame(-1)
assert(mgr:GetFOVAngle()==88)
pc.paused=true
frame()
assert(cam.FieldOfView==73 and mgr:GetFOVAngle()==95)
pc.paused=false
frame()
assert(mgr:GetFOVAngle()==88)
switch(character())
frame()
assert(cam.FieldOfView==73 and mgr:GetFOVAngle()==88)
settings(0,0)
frame(0,200)
third(pawn)
frame(1)
assert(pawn.CameraComponent.AttachParent==pawn.CapsuleComponent and pawn.CameraComponent.FieldOfView==80)
frame(-1)
released(pawn)
settings(0,90)
frame(0,200)
assert(mgr:GetFOVAngle()==90)
frame(1)
assert(pawn.CameraComponent.FieldOfView==80 and mgr:GetFOVAngle()==95)
frame(-1)
assert(mgr:GetFOVAngle()==90)
settings(95,0)
frame()
released(pawn)
-- Replay the reported 120, 30 and 70 degree settings against a camera
-- whose component value is overwritten by the game after every Lua tick.
switch(character())
pawn.CameraComponent.FieldOfView=70
shared["FirstPersonPOV.fov.v1"]=pawn.CameraComponent:GetAddress().."|80|70"
for _,angle in ipairs({120,30,70}) do
    configured("FirstPersonFOV = "..angle.."\nThirdPersonFOV = 0")
    frame(0,200)
    assert(mgr:GetFOVAngle()==95 and pawn.CameraComponent.FieldOfView==80)
    frame(1)
    for i=1,30 do
        pawn.CameraComponent.FieldOfView=95
        if i==3 then mgr.lock=0 end
        frame()
        assert(mgr:GetFOVAngle()==angle)
    end
    pawn.CameraComponent.FieldOfView=80
end
frame(-1)
assert(mgr:GetFOVAngle()==95 and mgr.lock==0)
mgr.lock=82
frame(0,200)
frame(1)
assert(mgr:GetFOVAngle()==70)
frame(-1)
assert(mgr:GetFOVAngle()==82)
mgr.lock=0
configured("FirstPersonFOV = 120\nThirdPersonFOV = 120\nStaminaX=-320 # test\nStaminaScale = 1.4")
switch(character())
pawn.hud.Space=0
pawn.hud.bAbsoluteLocation=true
frame(0,200)
assert(mgr:GetFOVAngle()==120)
frame(1)
assert(mgr:GetFOVAngle()==120 and pawn.hud.VehicleInfoWidget.AddGaugePos==-320)
assert(pawn.hud.VehicleInfoWidget.MaxScale==1.4 and pawn.hud.Space==1)
configured("FirstPersonFOV = 109\nThirdPersonFOV = 0\nStaminaHUD = false")
frame()
released(pawn)
assert(pawn.hud.Space==0 and pawn.hud.bAbsoluteLocation)
frame(1)
assert(mgr:GetFOVAngle()==109 and pawn.hud.AttachParent==pawn.CapsuleComponent)
frame(-1)
released(pawn)
-- Simulate the same upright-to-wall transition at different world headings.
local climber=character()
local mount=character(climber)
local cmsh=climber.Mesh
local getBone=cmsh.GetBoneIndex
local getSocket=cmsh.GetSocketLocation
local axisX,axisY,axisZ=0,0,1
function cmsh:GetBoneIndex(name)
    if name:ToString()=="spine_01" then return self.badRig and -1 or 3 end
    if name:ToString()=="neck_01" then return 4 end
    return getBone(self,name)
end
function cmsh:GetSocketLocation(name)
    if name:ToString()=="spine_01" then return {X=150,Y=220,Z=210} end
    if name:ToString()=="neck_01" then return {X=150+40*axisX,Y=220+40*axisY,Z=210+40*axisZ} end
    return getSocket(self,name)
end
local function wall(tilt,heading)
    local t,y=math.rad(tilt),math.rad(heading)
    axisX,axisY,axisZ=-math.sin(t)*math.cos(y),-math.sin(t)*math.sin(y),math.cos(t)
end
local function settle() for i=1,65 do frame() end end
switch(mount)
pc.yaw,pc.pitch=0,285
configured("LookDown=75")
frame(0,250)
frame(1)
first(mount,75)
pc.StaminaComponent.CurActionStateType=7
local mc=mount.CameraComponent
for _,heading in ipairs({0,90,-123,179}) do
    for _,tilt in ipairs({0,30,65,90}) do
        pc.yaw=heading
        wall(tilt,heading)
        settle()
        tracking(heading,tilt-75,0)
        close(pc.ViewPitchMin,tilt-75)
        close(mgr.ViewPitchMin,tilt-75)
        local pos=mc.world
        local h=cmsh.head
        close((pos.X-h.X)*axisX+(pos.Y-h.Y)*axisY+(pos.Z-h.Z)*axisZ,5)
        for relative=-180,180,3 do
            pc.yaw=heading+relative
            frame()
            local y,p=math.rad(mc.angles.Yaw),math.rad(mc.angles.Pitch)
            local dot=axisX*math.cos(p)*math.cos(y)+axisY*math.cos(p)*math.sin(y)+axisZ*math.sin(p)
            assert(dot>=-math.sin(math.rad(75))-0.00001,"view inside neck cone")
            close(mc.angles.Yaw,pc.yaw)
        end
    end
end
wall(90,0)
pc.yaw=0
settle()
close(mc.world.X,145)
close(mc.world.Z,cmsh.head.Z+11)
reloadFollow(true,"LookDown=75")
frame()
tracking(0,15,0)
pc.pitch=46
frame()
tracking(0,46,0)
reloadFollow(false,"LookDown=75")
pc.pitch=285
pc.StaminaComponent.CurActionStateType=1
mount.anim.CurVehicleState=7
frame()
tracking(0,15,0)
mount.anim.CurVehicleState=1
settle()
first(mount,75)
cmsh.badRig=true
pc.StaminaComponent.CurActionStateType=6
settle()
first(mount,75)
cmsh.badRig=false
settle()
tracking(0,15,0)
configured("LookDown=60")
frame()
released(mount)
frame(1)
tracking(0,30,0)
frame(-1)
released(mount)
frame(0,250)
frame(1)
switch(climber)
frame()
assert(climber.CameraComponent.bUsePawnControlRotation and pc.ViewPitchMin==-60)
frame(-1)
released(climber)
-- Reference-space hair root rotated 90 degrees about Z. A nested lock
-- lands 12 cm forward. Wide gear outside the facial region is ignored.
do
    local p=character()
    local m=p.Mesh
    local k=math.sqrt(.5)
    local scans=0
    function m:GetNumBones() scans=scans+1 return 5 end
    function m:GetBoneName(i) return FName(tostring(i)) end
    function m:GetParentBone(n)
        if n:ToString()=="3" then return FName("2") end
        return FName("Head")
    end
    function m:GetRefPoseTransform(i)
        if i==2 then return {Translation={X=10,Y=0,Z=0},Rotation={X=0,Y=0,Z=k,W=k}} end
        return {Translation=i==3 and {X=-12,Y=0,Z=0} or {X=5,Y=-23,Z=40},Rotation={X=0,Y=0,Z=0,W=1}}
    end
    pc.yaw,pc.pitch=0,0
    configured("EyeForward=7")
    switch(p)
    enter()
    close(p.CameraComponent.world.X,166)
    pc.pitch=55
    frame()
    close(p.CameraComponent.world.X,169)
    pc.pitch=0
    m.head.X=158
    frame()
    close(p.CameraComponent.world.X,172.5)
    for i=1,90 do frame() end
    close(p.CameraComponent.world.X,174)
    assert(scans==1)
    p.face.bHiddenInGame=false
    frame()
    assert(p.face.bOwnerNoSee)
    frame(-1)
    released(p)
    configured("AutoEyeClearance=false\nEyeForward=7")
    enter()
    close(p.CameraComponent.world.X,165)
    frame(-1)
    released(p)
    configured("EyeForward=21")
    enter()
    close(p.CameraComponent.world.X,179)
    frame(-1)
    released(p)
    print("PASS: nested front hair, aim up, run start, owner visibility, manual offset and minimum")
end
-- Evasion and sprint share one local input. Movement and unrelated
-- actions bound to the same physical key must never be blocked.
do
    local function mapping(action,key,ignored)
        return {Action=action,Key={KeyName=FName(key)},bShouldBeIgnored=ignored or false}
    end
    local function action(name)
        return obj("InputAction",{GetFName=function() return FName(name) end})
    end
    local dodge=action("IA_Evade_Player")
    local shift=mapping(action("IA_Shift"),"LeftShift")
    local other=mapping(action("IA_Menu"),"LeftShift")
    local preIgnored=mapping(dodge,"Gamepad_FaceButton_Right",true)
    local sprint=mapping(action("IA_Sprint"),"LeftControl")
    local unrelated=mapping(shift.Action,"Gamepad_FaceButton_Bottom")
    local back=mapping(action("IA_S"),"S")
    local right=mapping(action("IA_D"),"D")
    local left=mapping(action("IA_A"),"A")
    local custom=mapping(action("IA_RMB"),"RightMouseButton")
    local maps=arr(shift,other,preIgnored,sprint,unrelated,back,right,left,custom)
    pc.PlayerInputComponent=obj("DsInputComponent",{DefaultInputActionDataAsset=obj("Inputs",{Evasion=dodge})})
    pc.PlayerInput=obj("EnhancedPlayerInput",{EnhancedActionMappings=maps})
    local function ref(x) return {get=function() return x end} end
    pc.Player=obj("LocalPlayer",{InputHandler=obj("Handler",{KeyboardBinds={ForEach=function(_,fn)
        fn(ref(26),ref({Bind1_Key1=132,Bind1_Key2=0,Bind2_Key1=1,Bind2_Key2=2}))
    end}})})
    pc.PlayerInputComponent.DefaultInputActionDataAsset.IA_Default_Map={ForEach=function(_,fn)
        fn(ref(132),ref(custom.Action))
        fn(ref(1),ref(left.Action))
    end}
    local keys={}
    local oldKey=pc.IsInputKeyDown
    function pc:IsInputKeyDown(k) return keys[k.KeyName:ToString()] or false end
    pc.StaminaComponent.CurActionStateType=1
    configured("BlockBackwardSprintDodge=true")
    switch(character())
    pc.yaw,pc.pitch=0,0
    keys.S=true
    frame(0,200)
    assert(not shift.bShouldBeIgnored)
    frame(1)
    first(pawn)
    assert(custom.bShouldBeIgnored and not left.bShouldBeIgnored)
    for _,side in ipairs({"A","D"}) do
        keys[side]=true
        keys.LeftShift=true
        shift.bShouldBeIgnored=false -- engine clears on key up
        frame()
        assert(shift.bShouldBeIgnored and sprint.bShouldBeIgnored and not other.bShouldBeIgnored)
        assert(not unrelated.bShouldBeIgnored)
        keys[side]=false
        for j=1,20 do frame() assert(shift.bShouldBeIgnored) end
        keys.LeftShift=false
        keys.S=false
        frame()
        assert(not shift.bShouldBeIgnored and not sprint.bShouldBeIgnored and preIgnored.bShouldBeIgnored)
        keys[side]=false
        keys.S=true
    end
    keys.S=false
    for j=1,20 do frame() end
    assert(pawn.bUseControllerRotationYaw)
    keys.LeftShift,keys.W=true,true
    pc.StaminaComponent.CurActionStateType=5
    frame()
    assert(not shift.bShouldBeIgnored and not sprint.bShouldBeIgnored)
    for _,side in ipairs({"A","D"}) do
        keys[side]=true
        frame()
        assert(not shift.bShouldBeIgnored and not sprint.bShouldBeIgnored)
        assert(not custom.bShouldBeIgnored and not left.bShouldBeIgnored and not right.bShouldBeIgnored)
        keys[side]=false
    end
    keys.W,keys.S,keys.D=false,true,true
    frame()
    assert(shift.bShouldBeIgnored)
    assert(back.bShouldBeIgnored and right.bShouldBeIgnored and not left.bShouldBeIgnored)
    keys.D=false
    for i=1,8 do frame() assert(not back.bShouldBeIgnored and not right.bShouldBeIgnored) end
    pc.StaminaComponent.CurActionStateType=2
    pawn.facing.Yaw=120
    pawn.anim.playing=true
    pawn.montage=obj("AnimMontage",{GetFName=function() return FName("Run_End") end})
    frame()
    strafing(pawn)
    assert(shift.bShouldBeIgnored)
    pawn.montage.GetFName=function() return FName("Dash_Attack") end
    frame()
    assert(not pawn.bUseControllerRotationYaw)
    pawn.anim.playing,pawn.montage=false,nil
    keys.S=false
    pawn.rootMotion=true
    pawn.facing.Yaw=155
    frame()
    strafing(pawn)
    local seq=action("CH_Run_Turn180")
    local clip=obj("AnimMontage",{GetFName=function() return FName("AnimMontage_03214") end,
        SlotAnimTracks=arr({AnimTrack={AnimSegments=arr({AnimReference=seq})}})})
    pawn.montage=clip
    local blends=0
    function pawn.anim:Montage_Stop(t,m) assert(m==clip and t==0.04) blends=blends+1 end
    for i=1,12 do
        keys.S=i%2==0
        pawn.facing.Yaw=179
        frame()
        strafing(pawn)
    end
    seq.GetFName=function() return FName("Run_Attack_Stop") end
    frame()
    assert(blends==0 and not pawn.bUseControllerRotationYaw)
    seq.GetFName=function() return FName("Run_Stop") end
    keys.S=false
    pc.StaminaComponent.CurActionStateType=1
    frame()
    frame()
    assert(blends==1)
    pawn.rootMotion,pawn.montage=false,nil
    keys.S,keys.W=false,true
    frame()
    assert(shift.bShouldBeIgnored and not sprint.bShouldBeIgnored)
    keys.LeftShift=false
    frame()
    assert(not shift.bShouldBeIgnored)
    keys.W=false
    pc.yaw=180
    pawn.CharacterMovement.accel=500
    frame()
    assert(shift.bShouldBeIgnored)
    pawn.CharacterMovement.MovementMode=3
    frame()
    assert(not shift.bShouldBeIgnored)
    pawn.CharacterMovement.MovementMode=1
    frame()
    assert(shift.bShouldBeIgnored)
    frame(-1)
    assert(not shift.bShouldBeIgnored and preIgnored.bShouldBeIgnored)
    keys.S=true
    switch(character(character()))
    enter()
    assert(not shift.bShouldBeIgnored)
    switch(character())
    frame()
    assert(shift.bShouldBeIgnored)
    -- Replay Cerese's log. Sideways DASH, S+D, then STAND with the
    -- stop montage and a custom movement mode lasting another 440 ms.
    do
        keys.S,keys.D,keys.LeftShift=false,true,false
        pc.StaminaComponent.CurActionStateType=1
        switch(character())
        frame()
        local move=pawn.CharacterMovement
        local stops,walks,blends=0,0,0
        move.CustomMovementMode=0
        local fallback,pending,releasedKeys=nil,nil,{}
        function pawn:GetPendingMovementInputVector() return pending or {X=0,Y=0,Z=0} end
        function pawn:AddMovementInput(v,scale,force)
            assert(scale==1.0 and force==false)
            fallback=v
        end
        local findBefore=StaticFindObject
        local lib,cls,sub=obj("SubsystemLibrary"),obj("Class"),obj("LocalInput")
        function StaticFindObject(name)
            if name=="/Script/Engine.Default__SubsystemBlueprintLibrary" then return lib end
            if name=="/Script/EnhancedInput.EnhancedInputLocalPlayerSubsystem" then return cls end
            return findBefore(name)
        end
        function lib:GetLocalPlayerSubSystemFromPlayerController(controller,c)
            assert(controller==pc and c==cls)
            return sub
        end
        function sub:InjectInputVectorForAction(act,v,modifiers,triggers)
            local key=act:GetFName():ToString():sub(4)
            assert(pc.StaminaComponent.CurActionStateType==1 and pawn.montage and keys[key] and v.X==0 and #modifiers==0 and #triggers==0)
            releasedKeys[key]=(releasedKeys[key] or 0)+1
        end
        local exits=0
        function pawn.anim:Montage_SetPlayRate(m,rate)
            assert(m==pawn.montage and rate==8)
            exits=exits+1
        end
        function move:StopMovementImmediately()
            assert(self.MovementMode==6 and self.CustomMovementMode==3)
            stops=stops+1
            self.Velocity={X=0,Y=0,Z=0}
        end
        function move:SetMovementMode(mode,custom)
            assert(mode==1 and custom==0 and self.Velocity.X==0)
            walks=walks+1
            self.MovementMode,self.CustomMovementMode=mode,custom
        end
        local function setClip(name)
            pawn.montage=obj("AnimMontage",{GetFName=function() return FName("AnimMontage_03214") end,
                SlotAnimTracks=arr({AnimTrack={AnimSegments=arr({AnimReference=action(name)})}})})
        end
        function pawn.anim:Montage_Stop(t,m)
            assert(t==0.04 and m==pawn.montage)
            blends=blends+1
            pawn.montage=nil
        end
        local function beginDash()
            move.MovementMode,move.CustomMovementMode=1,0
            keys.W,keys.S=true,false
            pc.StaminaComponent.CurActionStateType=5
            setClip("DS_Cerese_Dash_Loop_Ani_Composite")
            frame()
            keys.W,keys.S=false,true
            frame()
            assert(back.bShouldBeIgnored and right.bShouldBeIgnored)
        end
        local function stopDash(state,custom,name)
            move.MovementMode,move.CustomMovementMode=6,custom
            move.Velocity.X=300
            pc.StaminaComponent.CurActionStateType=state
            setClip(name)
            frame()
            if move.MovementMode~=1 then
                assert(not back.bShouldBeIgnored and not right.bShouldBeIgnored)
            end
        end
        local ending="DS_Cerese_NewDash_End_Ani"
        beginDash()
        stopDash(1,3,ending)
        assert(move.MovementMode==1 and move.CustomMovementMode==0 and blends==0 and exits==1)
        assert(back.bShouldBeIgnored and right.bShouldBeIgnored)
        for i=1,21 do frame() assert(back.bShouldBeIgnored and right.bShouldBeIgnored and releasedKeys.D==1) end
        pawn.montage=nil
        frame()
        assert(not back.bShouldBeIgnored and not right.bShouldBeIgnored)
        assert(releasedKeys.D==1 and releasedKeys.S==1 and not fallback)
        for i=1,8 do frame() end
        assert(fallback)
        close(fallback.X,math.sqrt(0.5))
        close(fallback.Y,-math.sqrt(0.5))
        fallback=nil
        pending={X=1,Y=0,Z=0}
        frame()
        assert(not fallback)
        pending=nil
        assert(stops==1 and walks==1)
        pc.StaminaComponent.CurActionStateType=2
        for i=1,45 do frame() end
        assert(not fallback and releasedKeys.D==1 and releasedKeys.S==1)
        -- Other uses of this mode and normal stops must be left alone.
        stopDash(1,3,ending)
        beginDash()
        stopDash(4,3,ending)
        beginDash()
        stopDash(1,3,"DS_Cerese_Attack_Dash_End_Ani")
        beginDash()
        stopDash(1,9,ending)
        assert(stops==1 and walks==1)
        move.MovementMode,move.CustomMovementMode=1,0
        pawn.montage=nil
        keys.S,keys.D=false,false
        frame()
        pc.yaw=0
        for _,side in ipairs({"A","D"}) do
            keys[side]=true
            pc.StaminaComponent.CurActionStateType=2
            frame()
            assert(not left.bShouldBeIgnored and not right.bShouldBeIgnored)
            local releases=releasedKeys[side] or 0
            keys.W,keys[side]=true,true
            pc.StaminaComponent.CurActionStateType=5
            frame()
            assert(not shift.bShouldBeIgnored and not sprint.bShouldBeIgnored)
            keys.W=false
            frame()
            assert(sprint.bShouldBeIgnored and custom.bShouldBeIgnored and not shift.bShouldBeIgnored)
            assert((releasedKeys[side] or 0)==releases)
            assert(left.bShouldBeIgnored==(side=="A") and right.bShouldBeIgnored==(side=="D"))
            stopDash(1,3,ending)
            assert(left.bShouldBeIgnored==(side=="A") and right.bShouldBeIgnored==(side=="D"))
            if side=="A" then
                -- A stuck clip must never lock a movement key.
                for j=1,35 do frame() end
                pawn.montage=nil
            else
                pawn.montage=nil
                frame()
            end
            assert(not left.bShouldBeIgnored and not right.bShouldBeIgnored)
            if side=="D" then
                -- Reproduce the stuck D trace: normal movement never starts.
                for j=1,25 do frame() end
                assert(fallback and releasedKeys.D==releases+1)
                close(fallback.X,0)
                close(fallback.Y,1)
                for j=1,35 do frame() end
                assert(releasedKeys.D==releases+1 and not right.bShouldBeIgnored)
                fallback=nil
                keys.D,keys.W=false,true
                pc.StaminaComponent.CurActionStateType=2
                frame()
                keys.D=true
                for j=1,15 do frame() end
                assert(not right.bShouldBeIgnored and not sprint.bShouldBeIgnored and not fallback)
                keys.W=false
            else
                frame()
                assert(releasedKeys.A==releases+1)
                pc.StaminaComponent.CurActionStateType=2
                for j=1,25 do frame() end
                assert(not fallback)
            end
            keys[side]=false
            frame()
            assert(not fallback and not sprint.bShouldBeIgnored)
        end
        assert(exits==3 and blends==0)
        StaticFindObject=findBefore
        keys.S=true
        frame()
        print("PASS: D -> W+D -> D -> W -> W+D mappings, native restart, stuck-D fallback, key up, timeout and normal movement takeover")
        print("PASS: W, W+A, W+D sprint, release W to strafe, lateral dodge, held input and native takeover")
        print("PASS: Cerese sprint-to-S+D slide, movement restored once, unrelated custom actions preserved")
    end
    configured("BlockBackwardSprintDodge=false\nForwardOnlySprint=false")
    enter()
    assert(not shift.bShouldBeIgnored and not sprint.bShouldBeIgnored)
    frame(-1)
    pc.PlayerInputComponent,pc.PlayerInput,pc.Player=nil,nil,nil
    print("PASS: one-frame DASH break, held key restoration, generated turn and stop clips, S taps")
    pc.IsInputKeyDown=oldKey
    print("PASS: backward guard, mixed directions, separate bindings, mounts, reload and third-person restoration")
end
-- Recreate Ryza's measured 12.84 cm sweep with repeated client actions
-- and alternating head rotation, including the user's smoothing settings.
configured("IdleSway=0\nFollowStrength=20\nFollowSmoothing=0.5")
switch(character())
pc.StaminaComponent.CurActionStateType=1
pc.yaw,pc.pitch=0,0
enter()
for i=1,1600 do
    if i==801 then reloadFollow(true,"IdleSway=0\nFollowStrength=20\nFollowSmoothing=0.5") end
    pc.StaminaComponent.CurActionStateType=(i<=800 and i%550<370) and 26 or 1
    pawn.Mesh.head.Y=220+6.42*math.sin(i*0.02)
    pawn.Mesh.socket.Yaw=55*math.sin(i*0.02)
    frame()
    if i>=100 and (i<=800 or i>=900) then
        close(pawn.CameraComponent.world.Y,220)
        if i>800 then tracking(0,0,0) end
    end
end
pc.yaw,pc.pitch=33,-16
frame()
tracking(33,-16,0)
-- With IdleSway zero, a scripted idle should still rotate the view at
-- FollowStrength and track the head position while HeadFollow is enabled.
pc.StaminaComponent.CurActionStateType=26
pawn.Mesh.head.Y=226
pawn.Mesh.socket.Yaw=pawn.Mesh.worldRotation.Yaw+90+45
for i=1,600 do frame() end
tracking(42,-16,0)
close(pawn.CameraComponent.world.Y,226+7*math.sin(math.rad(42)))
pc.StaminaComponent.CurActionStateType=1
for i=1,50 do frame() end
tracking(33,-16,0)
pc.StaminaComponent.CurActionStateType=26
pawn.montage=obj("AnimMontage",{GetFName=function() return FName("Ryza_Skill_01") end})
pawn.Mesh.head.Y=226
pawn.Mesh.socket.Yaw=55
for i=1,80 do frame() end
tracking(33,-16,0)
assert(pawn.CameraComponent.world.Y>225)
pawn.montage=nil
pc.StaminaComponent.CurActionStateType=2
pawn.CharacterMovement.Velocity.X=150
for i=1,140 do frame() end
assert(math.abs(pawn.CameraComponent.angles.Yaw-33)>1)
frame(-1)
released(pawn)
pc.StaminaComponent.CurActionStateType=1
configured("IdleSway=100")
switch(character())
pc.yaw,pc.pitch=0,0
enter()
pawn.Mesh.head.Y=226
for i=1,160 do frame() end
close(pawn.CameraComponent.world.Y,226)
frame(-1)
released(pawn)
-- Exercise the new preset with the real settings file and the built-in defaults.
legacy=""
do
    local function named(name)
        return obj("Montage",{GetFName=function() return FName(name) end})
    end
    local function start()
        switch(character())
        pc.StaminaComponent.CurActionStateType=26
        pc.yaw,pc.pitch=10,-7
        pawn.Mesh.socket.Yaw=45
        frame(0,200)
        frame(1)
    end
    local function run(n) for j=1,n do frame() end end
    for _,source in ipairs({"package","built-in"}) do
        if source=="package" then dofile(script) else configured("") end
        start()
        pawn.montage=named("DS_Ryza_Idle_02_ani")
        pawn.anim.ActionTagCategory=2
        run(120)
        tracking(28,-7,0)
        local m=named("AnimMontage_472")
        m.SlotAnimTracks=arr({AnimTrack={AnimSegments=arr({AnimReference=named("DS_Ryza_Attack_Spin_ani")})}})
        pawn.montage=m
        pawn.anim.ActionTagCategory=1
        pawn.Mesh.socket.Yaw=-135
        frame()
        assert(pawn.CameraComponent.angles.Yaw>10 and pawn.CameraComponent.angles.Yaw<28)
        for j=1,130 do
            pawn.Mesh.socket.Yaw=(j*31)%360
            pc.yaw,pc.pitch=(j*5)%140-70,j%50-25
            frame()
            if j>6 then tracking(pc.yaw,pc.pitch,0) end
        end
        pawn.montage=nil
        run(12)
        tracking(pc.yaw,pc.pitch,0)
        pawn.montage=named("DS_Ryza_Skill_02")
        run(20)
        tracking(pc.yaw,pc.pitch,0)
        pc.yaw,pc.pitch=10,-7
        pawn.montage=nil
        pawn.Mesh.socket.Yaw=45
        run(16)
        tracking(10,-7,0)
        run(11)
        tracking(19,-7,0)
        run(12)
        tracking(28,-7,0)
        -- Non-descriptive combat clips, ordinary moving clips and rolls.
        pawn.montage=named("DS_Any_03")
        pawn.anim.ActionTagCategory=2
        run(10)
        tracking(10,-7,0)
        pawn.montage=named("DS_Ryza_Run_Loop")
        pc.StaminaComponent.CurActionStateType=2
        run(60)
        tracking(10,-7,0)
        pawn.montage=nil
        pc.StaminaComponent.CurActionStateType=4
        run(10)
        tracking(10,-7,0)
        frame(-1)
        released(pawn)
    end
    for _,factor in ipairs({0,25,100}) do
        configured("FollowStrength=40\nCombatFollow="..factor.."\nFollowSmoothing=1")
        start()
        pawn.montage=named("DS_Cerese_Atk_01")
        run(20)
        tracking(10+18*factor/100,-7,0)
        if factor==0 then
            pawn.Mesh.socket.Yaw=170
            run(200)
            pawn.Mesh.socket.Yaw=0
            pawn.montage=nil
            run(41)
            tracking(10,-7,0)
        end
        frame(-1)
        released(pawn)
    end
    -- Both sides, overshoot past the rear seam, immediate reversal,
    -- actor turning through world +/-180, and control pitch preservation.
    configured("HeadFollow=false")
    start()
    local before=yawWrites
    pc.yaw=114
    frame()
    tracking(80,-7,0)
    assert(pc.yaw==80 and yawWrites==before+1)
    pc.yaw=211
    frame()
    tracking(80,-7,0)
    pc.yaw=76
    frame()
    tracking(76,-7,0)
    pc.yaw=-100
    frame()
    tracking(-80,-7,0)
    pc.yaw=-75
    frame()
    tracking(-75,-7,0)
    pawn.facing.Yaw=100
    frame()
    tracking(20,-7,0)
    pawn.facing.Yaw=178
    pc.yaw=165
    frame()
    tracking(165,-7,0)
    pawn.facing.Yaw=-175
    pc.yaw=-80
    frame()
    tracking(-95,-7,0)
    before=yawWrites
    pc.bShowMouseCursor=true
    pc.yaw=0
    frame()
    assert(yawWrites==before and pawn.CameraComponent.bUsePawnControlRotation)
    pc.bShowMouseCursor=false
    pc.StaminaComponent.CurActionStateType=1
    pawn.facing.Yaw=0
    frame()
    assert(pawn.CameraComponent.bUsePawnControlRotation)
    frame(-1)
    released(pawn)
    pc.StaminaComponent.CurActionStateType=26
    pc.yaw=150
    frame()
    assert(yawWrites==before and pc.yaw==150)
    -- Only the final view is clipped when a head offset crosses the stop.
    configured("AnimationYawLimit=55\nFollowSmoothing=0\nCombatFollow=100")
    start()
    before=yawWrites
    pc.yaw=48
    frame()
    tracking(55,-7,0)
    assert(pc.yaw==48 and yawWrites==before)
    pc.StaminaComponent.CurActionStateType=1
    pawn.anim.playing=true
    pawn.montage=named("DS_Ryza_Attack_01")
    pc.yaw=120
    frame()
    tracking(55,-7,0)
    assert(pc.yaw==55)
    pawn.anim.playing=false
    pawn.montage=nil
    pawn.rootMotion=true
    pc.yaw=98
    frame()
    assert(pc.yaw==55)
    pawn.rootMotion=false
    pc.StaminaComponent.CurActionStateType=4
    pc.yaw=72
    frame()
    assert(pc.yaw==55)
    before=yawWrites
    pc.StaminaComponent.CurActionStateType=5
    pawn.montage=named("DS_Ryza_Dash_Loop_Ani")
    pc.yaw=-120
    frame()
    assert(pc.yaw==-120 and yawWrites==before)
    pawn.montage=nil
    frame(-1)
    released(pawn)
    configured("HeadFollow=false\nAnimationYawLimit=0")
    start()
    pc.yaw=175
    frame()
    assert(pc.yaw==175 and yawWrites==before)
    frame(-1)
    released(pawn)
    configured("AnimationYawLimit=35")
    switch(character(character()))
    pc.yaw=163
    frame(0,pawn.SpringArmData.CameraLagMinDistance)
    frame(1)
    assert(pc.yaw==163 and yawWrites==before and pawn.CameraComponent.AttachParent==pawn.CapsuleComponent)
    frame(-1)
    released(pawn)
    print("PASS: animation yaw limit, control input and view, overshoot, wrap, reversal, cursor, sprint, mount, third person and opt-out")
    print("PASS: hybrid attack, skill, evasion, combo gap, mouse, idle, recovery, 0/25/100 combat follow")
end
-- Drive the head through a three-Hz stride and measure the rendered view.
do
    local function bob(percent,follow,hz)
        configured("MovementFollow="..percent.."\nHeadFollow="..tostring(follow).."\nFollowStrength=100\nFollowSmoothing=0\nStabilize=0")
        pc.StaminaComponent.CurActionStateType=2
        pc.yaw,pc.pitch=0,0
        switch(character())
        local camera=pawn.CameraComponent
        local base=100
        function pawn.CapsuleComponent:K2_GetComponentLocation() return {X=150,Y=220,Z=base} end
        frame(0,200)
        frame(1)
        local height,pitch=0,0
        for i=1,4*hz do
            if i==2*hz then pc.StaminaComponent.CurActionStateType=5 end
            local step=math.sin(2*math.pi*3*i/hz)
            pawn.Mesh.head.Z=base+60+4*step
            pawn.Mesh.socket.Pitch=90+3*step
            frame()
            if i>=hz then
                height=math.max(height,math.abs(camera.world.Z-base-65))
                if follow then pitch=math.max(pitch,math.abs(camera.angles.Pitch)) end
            end
        end
        -- A raised platform or jump carries the capsule with no extra delay.
        local oldHeight=camera.world.Z
        base=base+100
        pawn.Mesh.head.Z=base+60
        pc.pitch=27
        frame()
        assert(math.abs(camera.world.Z-oldHeight-100)<0.3)
        if follow then assert(math.abs(camera.angles.Pitch-27)<0.4) end
        -- A scripted pose should regain full follow after leaving movement.
        pc.StaminaComponent.CurActionStateType=26
        pawn.Mesh.head.Z=base+35
        pawn.Mesh.socket.Pitch=105
        frame()
        assert(math.abs(camera.world.Z-base-40)<=8.0001)
        for i=1,3*hz do frame() end
        close(camera.world.Z,base+40)
        if follow then tracking(0,42,0) end
        frame(-1)
        released(pawn)
        return height,pitch
    end
    for _,hz in ipairs({30,60,144}) do
        frameSeconds=1/hz
        local h0,p0=bob(0,true,hz)
        local h25,p25=bob(25,true,hz)
        local h100,p100=bob(100,true,hz)
        local off=bob(25,false,hz)
        print(("Bob test %d Hz, peak cm %.2f/%.2f/%.2f, nod deg %.2f/%.2f/%.2f"):format(hz,h0,h25,h100,p0,p25,p100))
        close(h0,0)
        close(p0,0)
        close(h25,h100*0.25)
        close(p25,p100*0.25)
        assert(h100>3.7 and p100>2.8)
        close(h25,off)
    end
    frameSeconds=1/100
    print("PASS: MovementFollow 0/25/100, 30/60/144 Hz, mouse pitch, world travel, sustained stance and HeadFollow off")
end
-- Walking and sprinting share a stable camera, including STAND updates
-- while reversing direction. Keep mouse, capsule travel and combat separate.
do
    for _,amount in ipairs({0,50,100}) do
        configured("MovementFollow="..amount.."\nStabilize=0\nFollowSmoothing=0\nCombatFollow=25")
        pc.yaw,pc.pitch=0,0
        pc.StaminaComponent.CurActionStateType=2
        switch(character())
        local camera=pawn.CameraComponent
        local floor=100
        function pawn.CapsuleComponent:K2_GetComponentLocation() return {X=150,Y=220,Z=floor} end
        frame(0,200)
        frame(1)
        local m=amount/100
        for i=1,240 do
            local step=math.sin(i*0.2)
            if i==80 then pc.StaminaComponent.CurActionStateType=5 end
            if i==125 then pc.StaminaComponent.CurActionStateType=1 end
            if i==131 then pc.StaminaComponent.CurActionStateType=2 end
            if i==150 then floor=180 end
            pawn.Mesh.head.Z=floor+60+4*step
            pawn.Mesh.head.Y=220+3*step
            pawn.Mesh.socket.Yaw=15*step
            frame()
            if i>10 then
                local angle=6*step*m
                tracking(angle,0,0)
                close(camera.world.Z,floor+65+4*step*m)
                close(camera.world.Y,220+3*step*m+7*math.sin(math.rad(angle)))
            end
        end
        pc.pitch=17
        frame()
        close(camera.angles.Pitch,17)
        pc.StaminaComponent.CurActionStateType=26
        pawn.montage=obj("AnimMontage",{GetFName=function() return FName("DS_Test_Attack") end})
        pawn.Mesh.socket.Yaw=30
        for i=1,12 do frame() end
        tracking(3,17,0)
        pawn.montage=nil
        for i=1,50 do frame() end
        tracking(12,17,0)
        frame(-1)
        released(pawn)
    end
    print("PASS: MovementFollow 0/50/100, step height, lateral sway, sprint, reversals, world travel, mouse and combat")
end

-- Absolute bone rotation is the reference pose followed by the animation.
-- With an identity reference pose the mesh's +Y correction adds 90 degrees.
do
    local function prepare(reference)
        configured("YawReference="..reference.."\nHeadFollow=false\nAnimationYawLimit=80")
        switch(character())
        pc.StaminaComponent.CurActionStateType=26
        pc.yaw,pc.pitch=0,-5
        local m=pawn.Mesh
        local originalIndex,originalRotation=m.GetBoneIndex,m.GetSocketRotation
        function m:GetBoneIndex(n)
            if n:ToString()=="Pelvis" or n:ToString()=="spine_03" then return self.missing and -1 or 0 end
            return originalIndex(self,n)
        end
        function m:GetSocketRotation(n)
            if n:ToString()=="head" then return originalRotation(self,n) end
            return {Yaw=(self[n:ToString()] or 0)-90,Pitch=self.tilt or 0,Roll=0}
        end
        m.missing=reference=="Spine"
        frame(0,200)
        frame(1)
        return m
    end
    local function diff(a,b) return (a-b+180)%360-180 end
    for _,ref in ipairs({"Actor","sPiNe","Pelvis"}) do
        local m=prepare(ref)
        local before=yawWrites
        for i=1,72 do
            m.spine_03,m.Pelvis=i*10,-i*10
            frame()
            local sense=ref=="Actor" and 0 or ref=="Pelvis" and -1 or 1
            if ref=="Actor" then assert(pawn.CameraComponent.bUsePawnControlRotation or pawn.CameraComponent.angles.Yaw==0) else tracking(diff(sense*math.max(0,i*10-80),0),-5,0) end
            assert(pc.yaw==0 and yawWrites==before)
        end
        m.tilt=90
        frame()
        pc.StaminaComponent.CurActionStateType=2
        for i=1,80 do frame() end
        assert(pawn.CameraComponent.bUsePawnControlRotation)
        frame(-1)
        released(pawn)
    end
    local m=prepare("Spine")
    m.missing=true
    pc.yaw=155
    frame()
    tracking(80,-5,0)
    frame(-1)
    released(pawn)
    print("PASS: Actor, Spine, Pelvis, wrap, near-vertical, recentering, missing bone and no bone-driven aim")
    -- recorded yaw replay
end
-- Rapid left/right taps with a turn montage and a lingering blend.
do
    local prev=pc.IsInputKeyDown
    local keys={}
    function pc:IsInputKeyDown(k) return keys[k.KeyName:ToString()] or false end
    configured("AnimationYawLimit=80\nHeadFollow=true\nMovementFollow=0")
    switch(character())
    pc.StaminaComponent.CurActionStateType=1
    pc.yaw,pc.pitch=23,0
    pawn.facing.Yaw=pc.yaw
    frame(0,200)
    frame(1)
    local writes=yawWrites
    local sequence=obj("AnimSequence",{GetFName=function() return FName("CH_Run_Turn180") end})
    local turn=obj("AnimMontage",{GetFName=function() return FName("AnimMontage_03214") end,
        SlotAnimTracks=arr({AnimTrack={AnimSegments=arr({AnimReference=sequence})}})})
    for i=1,16 do
        keys.A,keys.D=i%2==0,i%2==1
        pc.StaminaComponent.CurActionStateType=2
        pawn.anim.playing=true
        pawn.montage=turn
        pawn.facing.Yaw=pc.yaw+(keys.A and -95 or 95)
        frame()
        strafing(pawn)
        pawn.montage=nil
        keys.A,keys.D=false,false
        pc.StaminaComponent.CurActionStateType=1
        pawn.facing.Yaw=pc.yaw+120
        frame()
        strafing(pawn)
        assert(yawWrites==writes and pc.yaw==23)
    end
    -- Let a long turn run past the initial guard with both keys up.
    pawn.montage=turn
    pawn.rootMotion=true
    for i=1,45 do
        pawn.facing.Yaw=155
        frame()
        strafing(pawn)
    end
    pawn.montage=nil
    for i=1,6 do frame() strafing(pawn) end
    assert(yawWrites==writes)
    pawn.rootMotion=false
    pawn.anim.playing=false
    for i=1,32 do frame() end
    pawn.anim.playing=true
    frame()
    assert(not pawn.bUseControllerRotationYaw)
    -- Named combat clips and skills must still control their own facing.
    keys.A=true
    pawn.montage=turn
    sequence.GetFName=function() return FName("DS_Ryza_Dash_Attack") end
    pawn.facing.Yaw=45
    frame()
    assert(not pawn.bUseControllerRotationYaw and pawn.facing.Yaw==45)
    pc.StaminaComponent.CurActionStateType=26
    pawn.montage=nil
    pawn.facing.Yaw=145
    frame()
    assert(not pawn.bUseControllerRotationYaw and yawWrites==writes+1)
    pc.StaminaComponent.CurActionStateType=1
    frame(-1)
    released(pawn)
    pc.IsInputKeyDown=prev
    print("PASS: A/D taps retain controller facing through turns and blend-out without moving camera yaw")
end
-- Controller zoom reads the same live distance without writing the arm.
do
    local oldDown,oldAxis=pc.IsInputKeyDown,pc.GetInputAnalogKeyState
    local keys,y={},0
    function pc:IsInputKeyDown(k)
        return keys[k.KeyName:ToString()] or oldDown(self,k)
    end
    function pc:GetInputAnalogKeyState(k)
        if k.KeyName:ToString()=="Gamepad_RightY" then return y end
        return oldAxis(self,k)
    end
    local function step(held,stick,distance,count)
        keys.Gamepad_DPad_Left,y=held,stick
        for i=1,count or 1 do frame(0,distance) end
        assert(pawn.SpringArmData.BeforeCameraLagDistance==distance)
    end
    pc.yaw,pc.pitch=0,0
    pc.StaminaComponent.CurActionStateType=1
    for _,hz in ipairs({30,60,144}) do
        frameSeconds=1/hz
        configured("HeadFollow=false\nReverseWheel=true")
        switch(character())
        step(false,1,200,hz)
        step(true,0.2,200,hz)
        third(pawn)
        step(true,0.85,390,hz)
        third(pawn)
        step(true,1,200,math.floor(hz*0.16))
        third(pawn)
        step(true,0.43,200,math.ceil(hz*0.14))
        first(pawn)
        step(false,-1,200,hz)
        step(true,-0.2,200,5)
        first(pawn)
        step(true,-0.85,260)
        released(pawn)
        -- A quick up to the nearest step must still allow third person.
        step(true,1,200)
        step(true,0,200)
        third(pawn)
        step(true,1,200)
        first(pawn)
        step(false,0,200)
        frame(1)
        released(pawn)
    end
    frameSeconds=1/100
    configured("HeadFollow=false")
    switch(character())
    local settings=obj("CameraLibrary",{Library={
        GamePadCameraZoomInOutValues=arr(550,400,275),
        GamePadCameraZoomInOutValues_Vehicle=arr(325,475,575)}})
    local cc=pc.CameraControllerComponent
    cc.CameraMoveV2_BP=obj("Class",{GetCDO=function() return settings end})
    step(true,1,400,50)
    third(pawn)
    step(true,0,275)
    step(true,1,275)
    first(pawn)
    step(true,-1,400)
    released(pawn)
    switch(character(character()))
    step(false,0,325)
    keys.Gamepad_RightStick_Up=true
    step(true,0,325)
    first(pawn)
    keys.Gamepad_RightStick_Up=false
    keys.Gamepad_RightStick_Down=true
    step(true,0,475)
    released(pawn)
    keys.Gamepad_RightStick_Down=false
    switch(character())
    settings.Library.GamePadCameraZoomInOutValues=arr(0,0.5,1)
    step(true,1,300,50)
    third(pawn)
    -- Drop the unfinished hold on release, menu and pawn changes.
    step(true,1,200,18)
    step(false,1,200,40)
    third(pawn)
    step(true,1,350)
    step(true,1,200,19)
    switch(character())
    step(true,1,200,8)
    third(pawn)
    mgr.CurrentCameraType=2
    step(true,1,200,18)
    mgr.CurrentCameraType=0
    step(true,1,200,10)
    third(pawn)
    pc.bShowMouseCursor=true
    step(true,1,200,60)
    third(pawn)
    pc.bShowMouseCursor=false
    pc.paused=true
    step(true,1,200,60)
    third(pawn)
    pc.paused=false
    step(true,1,200,8)
    third(pawn)
    step(true,0,200)
    step(true,1,200)
    first(pawn)
    pc.bShowMouseCursor=true
    step(true,-1,200)
    first(pawn)
    pc.bShowMouseCursor=false
    step(false,0,200)
    frame(-1)
    released(pawn)
    pc.IsInputKeyDown,pc.GetInputAnalogKeyState=oldDown,oldAxis
    cc.CameraMoveV2_BP=nil
    print("PASS: gamepad zoom 30/60/144 Hz, held and fresh push, deadzone, wheel, different mount steps, cursor and pause")
end
do
    local output=print
    local function capture(contents)
        local lines={}
        print=function(msg) lines[#lines+1]=msg end
        configured(contents)
        switch(character())
        pc.StaminaComponent.CurActionStateType=1
        pc.yaw,pc.pitch=0,0
        frame(0,200)
        frame(1)
        assert(pawn.CameraComponent.AttachParent==pawn.CapsuleComponent)
        for i=1,35 do frame() end
        frame(-1)
        released(pawn)
        print=output
        return table.concat(lines,"\n")
    end
    local quiet=capture("")
    assert(quiet=="",quiet)
    local warning=capture("LogZoom=false\nFirstPersonFOV=bad")
    assert(warning:find("Invalid setting: FirstPersonFOV",1,true) and not warning:find("Released camera",1,true),warning)
    local verbose=capture("LogZoom=true")
    assert(verbose:find("settings.txt loaded",1,true) and verbose:find("First person on foot",1,true)
        and verbose:find("Released camera (zoom out)",1,true),verbose)
    print("PASS: quiet defaults, opt-in zoom logs and settings warnings")
end
print("PASS: sprint facing, idle animation and standing sway, camera manager 30/70/120, wall-relative pitch, stamina pin/restore, rapid reversals, settings reload, strafe, backpedal, Alt, split and combined heads, FOV settings, stale overlap replay, active skill cameras, 0/25/50/75/100% tracking, idle turning, no third-person writes, action guards, zoom, mounts, swaps, menus, rollback, HeadFollow reload, pitch and restoration.")
