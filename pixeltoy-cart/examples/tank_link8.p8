pico-8 cartridge // http://www.pico-8.com
version 42
__lua__
-- tank link / 8 players
-- arrows: 8-way, o: fire, x: dodge
-- any button joins; 15s idle = ai
-- standard pico-8 api only
kill_heal=0.5 kill_heal_pct=0 player_hit_bonus=1 player_speed=1.3 player_reload=0.75 player_dodge_cd=45 ai_speed=0.9 ai_reload=1.25 ai_dodge_range=16 ai_dodge_width=4 ai_dodge_cd=120 team_mode=false menu_state=true menu_choice=1 team_win=0
function _init()
 srand(rnd(32767)+t()*128)
 -- bodies keep unique per-player colors in both modes; team is shown by the barrel color
 cols={8,12,10,11,14,9,7,13}
 dx={-1,1,0,0,-0.7071,0.7071,-0.7071,0.7071}
 dy={0,0,-1,1,-0.7071,-0.7071,0.7071,0.7071}
 tanks={}
 shots={}
 sparks={}
 items={}
 mines={}
 item_codes={'h','s','t','g','b','p','m','e'}
 item_colors={11,12,10,9,13,8,6,7}
 supply_timer=180
 round_id=(round_id or 0)+1
 round_left=255
 round_end=t()+255
 round_over=false
 leaders={}
 winner=0
 team_win=0
 topscore=0
 endtime=0
 clock=0
 shot_sfx_cd=0 wall_sfx_cd=0 dodge_sfx_cd=0 bounce_sfx_cd=0
 generate_map()
 local types={1,1,2,2,3,3,min(3,flr(rnd(3))+1),min(3,flr(rnd(3))+1)}
 for p=1,8 do
  local tank={id=p,x=-20,y=-20,dir=flr(rnd(8))+1,
   score=0,deaths=0,damage_done=0,damage_taken=0,shots_fired=0,shield_hits=0,
   cool=0,idle=0,dead=1,shield=2,shield_wait=0,
   spawn_safe=30,hurt=0,hurt_hp=false,shield_flash=0,shield_hit_x=1,shield_hit_y=0,ability_cd=0,dodge_press=false,
   dodge=0,dodge_safe=false,dodge_dir=1,
   weapon=0,weapon_time=0,power=0,burst=0,burst_gap=0,pickup_flash=0,
   think=0,aim=1,stuck=0,lock=0,step=0,style=(p+round_id-2)%3+1,team=team_mode and ((p-1)%2+1) or 0}
  local choice=min(#types,flr(rnd(#types))+1)
  set_class(tank,types[choice]) deli(types,choice)
  add(tanks,tank)
 end
 for t in all(tanks) do respawn(t,true) end
 for i=1,3 do spawn_supply(i+2) end
end

function is_bounty(t)
 return topscore>0 and t.score==topscore
end

function set_class(tank,kind)
 tank.kind=kind
 tank.base_hp=({2.5,3,5})[kind]
 tank.maxhp=tank.base_hp
 tank.speed=({1.2,0.85,0.6})[kind]
 tank.reload=({10,17,26})[kind]
 tank.base_damage=({0.75,1,1.5})[kind]
 tank.damage=tank.base_damage
 tank.shot_speed=({5,4,3})[kind]
 tank.shot_radius=({0,0.5,1})[kind]
 tank.hitbox=4
 tank.hp=tank.maxhp
end

function reward_kill(tank)
 local amount=kill_heal_pct>0 and tank.maxhp*kill_heal_pct or kill_heal
 if tank.dead==0 and amount>0 and tank.hp<tank.maxhp then
  tank.hp=min(tank.maxhp,tank.hp+amount)
  if tank.idle>0 then sfx(8,3) end
 end
end

function assign_cover()
 local pairs={}
 for i=1,#bricks,2 do
  bricks[i].steel=true bricks[i+1].steel=true
  add(pairs,i)
 end
 local count=max(1,flr(#bricks/10+0.5))
 for n=1,count do
  local choice=min(#pairs,flr(rnd(#pairs))+1)
  local i=pairs[choice]
  bricks[i].steel=false bricks[i+1].steel=false
  deli(pairs,choice)
 end
end

function wall(x,y,r)
 if x-r<2 or x+r>125 or y-r<11 or y+r>116 then return true end
 for b in all(bricks) do
  if b.hp>0 and x+r>=b.x and x-r<b.x+8 and
   y+r>=b.y and y-r<b.y+8 then return true end
 end
 return false
end

function map_connected()
 -- Test 8px floor cells using the tank's actual 3px collision radius.
 local open={}
 local total=0
 local first=0
 for row=0,11 do
  for col=0,13 do
   local key=row*14+col+1
   if not wall(12+col*8,20+row*8,3) then
    open[key]=true total+=1 first=key
   end
  end
 end
 if total<96 then return false end
 local queue={first}
 open[first]=false
 local head=1
 while head<=#queue do
  local key=queue[head]
  local col=(key-1)%14
  local row=flr((key-1)/14)
  for d=1,4 do
   local nx=col+dx[d]
   local ny=row+dy[d]
   local next=ny*14+nx+1
   if nx>=0 and nx<14 and ny>=0 and ny<12 and open[next] then
    open[next]=false add(queue,next)
   end
  end
  head+=1
 end
 return #queue==total
end

function generate_map()
 -- Mirror brick pairs, reserving the outer ring and central cross.
 for attempt=1,8 do
  bricks={}
  for y=3,12 do
   for x=2,6 do
    if y!=7 and y!=8 and rnd(1)<0.44 then
     add(bricks,{x=x*8,y=y*8,hp=2})
     add(bricks,{x=(15-x)*8,y=y*8,hp=2})
    end
   end
  end
  if #bricks>=24 and #bricks<=52 and map_connected() then assign_cover() return end
 end
 -- Bounded fallback: isolated pairs cannot enclose a floor cell.
 bricks={}
 for y=40,80,40 do
  for x=24,40,16 do
   add(bricks,{x=x,y=y,hp=2})
   add(bricks,{x=120-x,y=y,hp=2})
  end
 end
 assign_cover()
end

function clearline(x,y,tx,ty)
 local d=max(abs(tx-x),abs(ty-y))
 if d<1 then return true end
 for n=4,d,4 do
  if wall(x+(tx-x)*n/d,y+(ty-y)*n/d,0) then return false end
 end
 return true
end

function burst(x,y,c)
 for i=1,7 do
  local a=rnd(1)
  add(sparks,{x=x,y=y,vx=cos(a)*(0.3+rnd(1)),
   vy=sin(a)*(0.3+rnd(1)),life=8+rnd(9),c=c})
 end
end

function respawn(t,initial)
 local safe={}
 local best=nil
 local far=-1
 for y=16,112,8 do
  for x=6,118,8 do
   if not wall(x,y,3) then
    local near=30000
    local free=true
    for o in all(tanks) do
     if o!=t and o.dead==0 then
      local ax=abs(o.x-x)
      local ay=abs(o.y-y)
      if ax<8 and ay<8 then free=false end
      near=min(near,ax*ax+ay*ay)
     end
    end
    if free then
     local pos={x=x,y=y}
     if near>far then far=near best=pos end
     if near>=400 then add(safe,pos) end
    end
   end
  end
 end
 if #safe>0 then best=safe[flr(rnd(#safe))+1] end
 if not best then t.dead=1 return end
 if not initial then set_class(t,min(3,flr(rnd(3))+1)) end
 t.x=best.x t.y=best.y t.dead=0
 t.hp=t.maxhp t.shield=2 t.shield_wait=0 t.spawn_safe=30
 t.hurt=0 t.hurt_hp=false t.shield_flash=0 t.dodge=0 t.dodge_safe=false t.cool=15
 t.weapon=0 t.weapon_time=0 t.power=0 t.burst=0 t.pickup_flash=0
 t.stuck=0 t.lock=0
 sfx(4,3)
end

function direction(vx,vy)
 if vx<0 then
  if vy<0 then return 5 end
  if vy>0 then return 7 end
  return 1
 elseif vx>0 then
  if vy<0 then return 6 end
  if vy>0 then return 8 end
  return 2
 end
 if vy<0 then return 3 end
 if vy>0 then return 4 end
 return 0
end

function fits(t,x,y)
 if wall(x,y,3) then return false end
 for o in all(tanks) do
  if o!=t and o.dead==0 and abs(x-o.x)<6 and abs(y-o.y)<6 then
   return false
  end
 end
 return true
end

function speed_of(t)
 return t.speed*(t.idle>0 and player_speed or ai_speed)
end

function move_tank(t,d)
 t.dir=d
 local speed=speed_of(t)
 local nx=t.x+dx[d]*speed
 local ny=t.y+dy[d]*speed
 -- Check both axes so diagonals cannot cut through solid corners.
 if not fits(t,nx,t.y) or not fits(t,t.x,ny) or not fits(t,nx,ny) then
  return false
 end
 t.x=nx t.y=ny t.step+=1
 return true
end

function move_dodge(t)
 local oldx=t.x
 local oldy=t.y
 local speed=speed_of(t)
 local vx=dx[t.dodge_dir]*speed
 local vy=dy[t.dodge_dir]*speed
 if fits(t,t.x+vx,t.y) then t.x+=vx end
 if fits(t,t.x,t.y+vy) then t.y+=vy end
 t.dir=t.dodge_dir
 if t.x!=oldx or t.y!=oldy then t.step+=1 return true end
 return false
end

function emit_shot(t,spread)
 if #shots>=128 then return end
 local angle=(spread or 0)*0.0625
 local vx=dx[t.dir]*cos(angle)-dy[t.dir]*sin(angle)
 local vy=dx[t.dir]*sin(angle)+dy[t.dir]*cos(angle)
 t.shots_fired=(t.shots_fired or 0)+1
 if t.idle>0 then
  sfx(0,0)
 elseif shot_sfx_cd<=0 then
  sfx(0,0) shot_sfx_cd=8
 end
 local radius=t.shot_radius
 local speed=t.shot_speed
 add(shots,{x=t.x+vx*(3-radius),y=t.y+vy*(3-radius),vx=vx,vy=vy,
  radius=radius,speed=speed,
  dir=t.dir,owner=t.id,damage=t.damage*(t.power>0 and 1.25 or 1),
  bounces=t.weapon==5 and 1 or 0,life=flr((165+speed-1)/speed)})
end

function fire(t)
 if t.cool>0 then return end
 t.cool=flr(t.reload*(t.idle>0 and player_reload or ai_reload)+0.5)
 if t.weapon==4 and t.weapon_time>0 then
  for spread=-1,1 do emit_shot(t,spread) end
 else emit_shot(t) end
 if t.weapon==3 and t.weapon_time>0 then t.burst=2 t.burst_gap=3 end
end

function reflect_shot(s,flipx,flipy)
 if s.bounces<=0 then s.life=0 return end
 if flipx then s.vx=-s.vx end
 if flipy then s.vy=-s.vy end
 s.dir=direction(s.vx,s.vy)
 s.bounces-=1
 burst(s.x,s.y,13)
 local shooter=tanks[s.owner]
 local human=shooter and shooter.idle>0
 if human or bounce_sfx_cd<=0 then
  sfx(9,1)
  if not human then bounce_sfx_cd=10 end
 end
end

function advance_shot(s)
 s.vx=s.vx or dx[s.dir]
 s.vy=s.vy or dy[s.dir]
 s.bounces=s.bounces or 0
 local radius=s.radius or 0
 local shooter=tanks[s.owner]
 local myteam=shooter and shooter.team
 local bonus=shooter and shooter.idle>0 and player_hit_bonus or 0
 local nx=s.x+s.vx
 local ny=s.y+s.vy
 if nx-radius<2 or nx+radius>125 or ny-radius<11 or ny+radius>116 then
  reflect_shot(s,nx-radius<2 or nx+radius>125,ny-radius<11 or ny+radius>116)
  return
 end
 for b in all(bricks) do
  if b.hp>0 and nx+radius>=b.x and nx-radius<b.x+8 and ny+radius>=b.y and ny-radius<b.y+8 then
   if b.steel and s.bounces>0 then
    local flipx=wall(nx,s.y,radius)
    local flipy=wall(s.x,ny,radius)
    if not flipx and not flipy then flipx=true flipy=true end
    reflect_shot(s,flipx,flipy)
   else
    if not b.steel then b.hp=max(0,b.hp-s.damage) end
    s.life=0 burst(s.x,s.y,b.steel and 6 or 9)
    local shooter=tanks[s.owner]
    local human=shooter and shooter.idle>0
    if human or wall_sfx_cd<=0 then
     sfx(1,1)
     if not human then wall_sfx_cd=8 end
    end
   end
   return
  end
 end
 s.x=nx s.y=ny
 for tank in all(tanks) do
  if tank.id!=s.owner and tank.dead==0 and not (team_mode and tank.team==myteam) and abs(nx-tank.x)<=tank.hitbox+radius+bonus and abs(ny-tank.y)<=tank.hitbox+radius+bonus then
   s.life=0 hit_tank(tank,s) return
  end
 end
end

function activate_dodge(t,dir)
 if t.dead>0 or t.ability_cd>0 or t.dodge>0 then return false end
 t.dodge=6 t.dodge_dir=dir or t.dir t.dodge_safe=true t.ability_cd=t.idle>0 and player_dodge_cd or ai_dodge_cd
 burst(t.x,t.y,13)
 if t.idle>0 then
  sfx(7,3)
 elseif dodge_sfx_cd<=0 then
  sfx(7,3) dodge_sfx_cd=15
 end
 return true
end

function hit_tank(t,shot)
 -- Even an absorbed attack delays shield regeneration.
 t.shield_wait=150
 if t.spawn_safe>0 or t.hurt>0 or t.dodge>0 or t.dodge_safe then return false end
 t.hurt=12
 if t.shield>0 then
  t.hurt_hp=false t.shield_flash=6
  local dir=shot.dir or 1
  t.shield_hit_x=-(shot.vx or dx[dir])
  t.shield_hit_y=-(shot.vy or dy[dir])
  t.shield-=1
  local owner=tanks[shot.owner]
  if owner then owner.shield_hits=(owner.shield_hits or 0)+1 end
  burst(t.x,t.y,12) sfx(t.shield==0 and 1 or 2,2)
  return true
 end
 t.hurt_hp=true
 local before=t.hp
 t.hp=max(0,t.hp-(shot.damage or 1))
 local dealt=before-t.hp
 t.damage_taken=(t.damage_taken or 0)+dealt
 local attacker=tanks[shot.owner]
 if attacker then attacker.damage_done=(attacker.damage_done or 0)+dealt end
 burst(t.x,t.y,cols[t.id]) sfx(2,2)
 if t.hp<=0 then
  t.deaths=(t.deaths or 0)+1
  t.dead=90 t.weapon=0 t.weapon_time=0 t.power=0 t.burst=0 t.shield=0 t.dodge=0
  drop_item(t) sfx(3,2)
  local owner=tanks[shot.owner]
  if owner then owner.score=min(99,owner.score+1+(is_bounty(t) and 1 or 0)) reward_kill(owner) end
 end
 return true
end

function useful(t,item)
 if item.kind==1 then return t.hp<t.maxhp end
 if item.kind==2 then return t.shield<2 end
 if item.kind==6 then return t.power<180 end
 if item.kind>=7 then return true end
 return t.weapon!=item.kind or t.weapon_time<240
end

function add_item(x,y,kind)
 if #items>=6 then return false end
 add(items,{x=x,y=y,kind=kind or min(#item_codes,flr(rnd(#item_codes))+1),life=300})
 return true
end

function spawn_supply(kind)
 if #items>=6 then return false end
 local free={}
 for y=16,112,8 do
  for x=6,118,8 do
   local valid=not wall(x,y,3)
   for item in all(items) do
    if abs(x-item.x)<12 and abs(y-item.y)<12 then valid=false end
   end
   for tank in all(tanks) do
    if tank.dead==0 and abs(x-tank.x)<10 and abs(y-tank.y)<10 then valid=false end
   end
   if valid then add(free,{x=x,y=y}) end
  end
 end
 if #free==0 then return false end
 local pos=free[min(#free,flr(rnd(#free))+1)]
 return add_item(pos.x,pos.y,kind)
end

function drop_item(t)
 if #items>=6 then deli(items,1) end
 add_item(t.x,t.y)
end

function collect(t,item)
 if item.kind==1 then t.hp=min(t.maxhp,t.hp+1)
 elseif item.kind==2 then t.shield=2 t.shield_wait=0
 elseif item.kind==6 then t.power=180
 elseif item.kind==7 then
  add(mines,{x=t.x,y=t.y,owner=t.id,life=180,arm=30})
 elseif item.kind==8 then
  for o in all(tanks) do
   local same=team_mode and o.team==t.team
   if o.id!=t.id and o.dead==0 and not same and abs(o.x-t.x)<24 and abs(o.y-t.y)<24 then
    o.shield=max(0,o.shield-1) o.shield_wait=150 o.dodge=0 o.dodge_safe=false o.ability_cd=max(o.ability_cd,30)
    burst(o.x,o.y,12)
   end
  end
  sfx(2,2)
 else t.weapon=item.kind t.weapon_time=240 t.burst=0 end
 t.pickup_flash=30
 t.pickup_kind=item.kind
 burst(t.x,t.y,item_colors[item.kind])
 sfx(6,3)
end

function update_items()
 for i=#items,1,-1 do
  local item=items[i]
  item.life-=1
  if item.life>0 then
   for tank in all(tanks) do
    if tank.dead==0 and useful(tank,item) and
     abs(tank.x-item.x)<5 and abs(tank.y-item.y)<5 then
     collect(tank,item) item.life=0 break
    end
   end
  end
  if item.life<=0 then deli(items,i) end
 end
end

function finish_round()
 leaders={}
 if team_mode then
  local s1,s2=0,0
  for tank in all(tanks) do
   if tank.team==1 then s1+=tank.score else s2+=tank.score end
  end
  local best=max(s1,s2)
  for tank in all(tanks) do
   if (tank.team==1 and s1==best) or (tank.team==2 and s2==best) then add(leaders,tank.id) end
  end
  winner=leaders[1] team_win=s1==s2 and 0 or (s1>s2 and 1 or 2)
 else
  local best=-1
  for tank in all(tanks) do
   if tank.score>best then best=tank.score leaders={} end
   if tank.score==best then add(leaders,tank.id) end
  end
  winner=leaders[1]
 end
 round_over=true endtime=150
 sfx(5,3)
end

function score_text(tank)
 local score=min(99,max(0,tank.score))
 return tank.id..':'..(score<10 and '0' or '')..score
end

function ai(t)
 if t.dodge>0 then fire(t) return end
 local style=t.style or 1
 if t.ability_cd==0 then
  for shot in all(shots) do
   local ax=t.x-shot.x
   local ay=t.y-shot.y
   local so=tanks[shot.owner]
   if shot.owner!=t.id and not (team_mode and so and so.team==t.team) and abs(ax)<ai_dodge_range and abs(ay)<ai_dodge_range and
    ax*(shot.vx or dx[shot.dir])+ay*(shot.vy or dy[shot.dir])>0 and
    abs(ax*(shot.vy or dy[shot.dir])-ay*(shot.vx or dx[shot.dir]))<ai_dodge_width then
    local dir=direction(-(shot.vy or dy[shot.dir]),shot.vx or dx[shot.dir])
    if not fits(t,t.x+dx[dir]*4,t.y+dy[dir]*4) then dir=direction(shot.vy or dy[shot.dir],-(shot.vx or dx[shot.dir])) end
    activate_dodge(t,dir) break
   end
  end
 end
 local prize=nil
 local prize_distance=style==2 and 48 or style==3 and 40 or 24
 for item in all(items) do
  local distance=abs(item.x-t.x)+abs(item.y-t.y)
  if useful(t,item) and distance<prize_distance and
   clearline(t.x,t.y,item.x,item.y) then
   prize=item prize_distance=distance
  end
 end
 if prize then
  local vx=abs(prize.x-t.x)<2 and 0 or prize.x-t.x
  local vy=abs(prize.y-t.y)<2 and 0 or prize.y-t.y
  local dir=direction(vx,vy)
  if dir>0 and move_tank(t,dir) then return end
 end
 local target=nil
 local distance=1000
 for o in all(tanks) do
  if o!=t and o.dead==0 and not (team_mode and o.team==t.team) then
   local d=abs(t.x-o.x)+abs(t.y-o.y)
   if d-(is_bounty(o) and 24 or 0)<distance then target=o distance=d end
  end
 end
 if not target then return end
 local ax=target.x-t.x
 local ay=target.y-t.y
 if style==3 and t.hp<=t.maxhp/2 and distance<24 then
  local dir=direction(-ax,-ay)
  if dir>0 and move_tank(t,dir) then return end
 end
 local lined=false
 if abs(ax)<4 then
  t.dir=ay<0 and 3 or 4
  lined=true
 elseif abs(ay)<4 then
  t.dir=ax<0 and 1 or 2
  lined=true
 elseif abs(abs(ax)-abs(ay))<4 then
  t.dir=direction(ax,ay)
  lined=true
 end
 if lined then
  if clearline(t.x,t.y,target.x,target.y) then
   t.lock=(t.lock or 0)+1
   local delay=style==1 and 7 or style==2 and 12 or 9
   if t.lock<delay then return end
  else
   t.lock=0
  end
  fire(t)
  if distance<22 then return end
 else
  t.lock=0
 end
 t.think-=1
 if t.think<=0 then
  local r=style==1 and 0.20 or style==2 and 0.38 or 0.26
  if rnd(1)<r then t.aim=flr(rnd(8))+1
  elseif abs(ax)>abs(ay)*2 then t.aim=ax<0 and 1 or 2
  elseif abs(ay)>abs(ax)*2 then t.aim=ay<0 and 3 or 4
  else t.aim=direction(ax,ay) end
  t.think=(style==1 and 12 or style==2 and 20 or 15)+flr(rnd(style==1 and 16 or style==2 and 28 or 22))
 end
 if move_tank(t,t.aim) then t.stuck=0
 else
  t.stuck+=1
  if t.stuck>3 then
   fire(t)
   t.aim=flr(rnd(8))+1
   t.think=8
  end
 end
 if rnd(1)<0.006 then fire(t) end
end

function _update()
 if menu_state then
  local start=false
  for p=0,7 do if btn(4,p) then start=true end end
  if start then team_mode=menu_choice==2 menu_state=false _init() return end
  if btn(0,0) or btn(2,0) then menu_choice=1 end
  if btn(1,0) or btn(3,0) then menu_choice=2 end
  return
 end
 clock=(clock+1)%30000
 shot_sfx_cd=max(0,shot_sfx_cd-1)
 wall_sfx_cd=max(0,wall_sfx_cd-1)
 dodge_sfx_cd=max(0,dodge_sfx_cd-1)
 bounce_sfx_cd=max(0,bounce_sfx_cd-1)
 if round_over then
  endtime-=1
  if endtime<=0 then _init() end
  return
 end
 topscore=0
 for t in all(tanks) do topscore=max(topscore,t.score) end
 round_left=max(0,round_end-t())
 if round_left<=0 then finish_round() return end
 supply_timer-=1
 if supply_timer<=0 then spawn_supply() supply_timer=180 end
 for t in all(tanks) do
  local pressed=false
  for b=0,5 do
   if btn(b,t.id-1) then pressed=true end
  end
  if pressed then t.idle=450 else t.idle=max(0,t.idle-1) end
  local dodge_down=btn(5,t.id-1)
  local dodge_edge=dodge_down and not t.dodge_press
  t.dodge_press=dodge_down
  t.cool=max(0,t.cool-1)
  t.dodge_safe=false
  t.spawn_safe=max(0,t.spawn_safe-1)
  t.hurt=max(0,t.hurt-1)
  t.shield_flash=max(0,(t.shield_flash or 0)-1)
  t.shield_wait=max(0,t.shield_wait-1)
  if t.dead==0 and t.shield<2 and t.shield_wait==0 then
   t.shield=2 burst(t.x,t.y,12) sfx(4,3)
  end
  t.ability_cd=max(0,t.ability_cd-1)
  t.weapon_time=max(0,t.weapon_time-1)
  t.power=max(0,t.power-1)
  if t.weapon_time==0 then t.weapon=0 t.burst=0 end
  t.pickup_flash=max(0,t.pickup_flash-1)
  if t.dead==0 and t.burst>0 then
   t.burst_gap-=1
   if t.burst_gap<=0 then
    emit_shot(t) t.burst-=1 t.burst_gap=3
   end
  end
  if t.dead>0 then
   t.dead-=1
   if t.dead==0 then respawn(t) end
  elseif t.idle>0 then
   local vx=0
   local vy=0
   if btn(0,t.id-1) then vx-=1 end
   if btn(1,t.id-1) then vx+=1 end
   if btn(2,t.id-1) then vy-=1 end
   if btn(3,t.id-1) then vy+=1 end
   local d=direction(vx,vy)
   if d>0 and t.dodge==0 then move_tank(t,d) end
   if dodge_edge then activate_dodge(t,d>0 and d or t.dir) end
   if btn(4,t.id-1) then fire(t) end
  else ai(t) end
  if t.dead==0 and t.dodge>0 then
   t.dodge_safe=true
   for step=1,4 do
    if not move_dodge(t) then break end
   end
   t.dodge-=1
  end
 end
 for i=#shots,1,-1 do
  local s=shots[i]
  for step=1,s.speed or 3 do
   if s.life<=0 then break end
   advance_shot(s)
  end
  s.life-=1
  if s.life<=0 then deli(shots,i) end
 end
 update_items()
 for i=#mines,1,-1 do
  local m=mines[i]
  m.life-=1
  if m.arm>0 then m.arm-=1 end
  if m.life<=0 then deli(mines,i)
  elseif m.arm<=0 then
   local owner=tanks[m.owner]
   for tank in all(tanks) do
    local same=team_mode and owner and tank.team==owner.team
    if tank.dead==0 and tank.id!=m.owner and not same and abs(tank.x-m.x)<5 and abs(tank.y-m.y)<5 then
     hit_tank(tank,{owner=m.owner,damage=1,dir=1,vx=1,vy=0})
     burst(m.x,m.y,9) sfx(1,1)
     deli(mines,i)
     break
    end
   end
  end
 end
 for i=#sparks,1,-1 do
  local s=sparks[i]
  s.x+=s.vx s.y+=s.vy s.life-=1
  if s.life<=0 then deli(sparks,i) end
 end
end

function draw_shield(t,x,y)
 local radius=t.kind==3 and 7 or 6
 if t.shield>0 then
  local start=t.shield==2 and 0.04 or 0.08
  local length=t.shield==2 and 0.17 or 0.09
  local color=t.shield==2 and 12 or (clock%24<16 and 13 or 1)
  for quarter=0,3 do
   for step=0,3 do
    local a=quarter*0.25+start+length*step/4
    local b=quarter*0.25+start+length*(step+1)/4
    line(x+cos(a)*radius,y+sin(a)*radius,x+cos(b)*radius,y+sin(b)*radius,color)
   end
  end
  if t.shield==2 and clock%60<10 then
   local angle=clock/60
   pset(x+cos(angle)*radius,y+sin(angle)*radius,7)
  end
 end
 if (t.shield_flash or 0)>0 then
  local vx=t.shield_hit_x or 1
  local vy=t.shield_hit_y or 0
  local px=-vy local py=vx
  line(x+vx*(radius-1)+px*2,y+vy*(radius-1)+py*2,
   x+vx*radius,y+vy*radius,7)
  line(x+vx*radius,y+vy*radius,
   x+vx*(radius-1)-px*2,y+vy*(radius-1)-py*2,7)
 end
 if t.spawn_safe>0 and clock%8<5 then
  local r=t.kind==3 and 6 or 5
  for sx=-1,1,2 do for sy=-1,1,2 do
   line(x+sx*r,y+sy*r,x+sx*(r-2),y+sy*r,7)
   line(x+sx*r,y+sy*r,x+sx*r,y+sy*(r-2),7)
  end end
 end
end

function draw_tank(t)
 if t.dead>0 then
  circ(t.x,t.y,min(8,3+(90-t.dead)/8),cols[t.id])
  print(flr((t.dead+29)/30),t.x-1,t.y-2,7)
  return
 end
 local x=flr(t.x)
 local y=flr(t.y)
 local c=cols[t.id]
 if t.dodge_safe then line(x-dx[t.dodge_dir]*7,y-dy[t.dodge_dir]*7,x,y,13) end
 draw_shield(t,x,y)
 local ux=dx[t.dir] local uy=dy[t.dir]
 local px=-uy local py=ux
 local width=({1,2,3})[t.kind]
 local length=t.kind==3 and 4 or 3
 for side=-1,1,2 do
  local offset=side*(width+1)
  line(x-ux*length+px*offset,y-uy*length+py*offset,
   x+ux*length+px*offset,y+uy*length+py*offset,5)
 end
 for forward=-2,2 do
  local half=t.kind==1 and (forward>0 and 0 or 1) or width
  line(x+ux*forward-px*half,y+uy*forward-py*half,
   x+ux*forward+px*half,y+uy*forward+py*half,c)
 end
 circfill(x,y,1,1)
  local barrel=({4,5,7})[t.kind]
  for step=1,barrel do
   if wall(t.x+ux*step,t.y+uy*step,0) then barrel=step-1 break end
  end
  if team_mode and t.team==2 then
   -- team 2: twin barrel (same length/colour, distinct silhouette)
   line(x+px,y+py,x+ux*barrel+px,y+uy*barrel+py,c)
   line(x-px,y-py,x+ux*barrel-px,y+uy*barrel-py,c)
  else
   -- team 1 and ffa: single barrel
   line(x,y,x+ux*barrel,y+uy*barrel,c)
  end
 if t.hurt>0 and t.hurt_hp and clock%4<2 then rect(x-2,y-2,x+2,y+2,7) end
 local hy=y<22 and y+7 or y-8
 rectfill(x-4,hy,x+4,hy+1,0)
 local health=flr(9*t.hp/t.maxhp+0.999)
 if health>0 then
  rectfill(x-4,hy,x-5+health,hy+1,t.hp>t.maxhp/2 and 11 or 8)
 end
 if t.idle>0 then pset(x,y-5,7) end
 if t.weapon_time>0 then print(item_codes[t.weapon],x+5,y-2,item_colors[t.weapon]) end
 if t.power>0 then pset(x-5,y+3,8) pset(x+5,y+3,8) end
  if is_bounty(t) then
   local by=max(11,y-11)
   pset(x,by,9) pset(x-1,by+1,9) pset(x+1,by+1,9)
  end
  if t.pickup_flash>0 then
  print(item_codes[t.pickup_kind],x-1,max(11,y-12-flr((30-t.pickup_flash)/8)),7)
 end
end

function _draw()
 if menu_state then
  cls(1)
  print('tank link 8',32,30,7)
  print('z:start',50,66,6)
  print(menu_choice==1 and '> ffa' or '  ffa',42,80,menu_choice==1 and 10 or 13)
  print(menu_choice==2 and '> 4v4' or '  4v4',42,90,menu_choice==2 and 10 or 13)
  print('arrows:mode',38,106,6)
  return
 end
 cls(1)
 rectfill(0,0,127,7,0)
 if team_mode then
  local s1,s2=0,0
  for t in all(tanks) do if t.team==1 then s1+=t.score else s2+=t.score end end
   print('t1',1,1,7) line(10,4,14,4,7) print(s1,16,1,7)
   print('t2',26,1,7) line(35,3,39,3,7) line(35,5,39,5,7) print(s2,41,1,7)
 else print('arrows z:fire x:dodge',1,1,6) end
 local seconds=flr(round_left+0.999)
 print('time:'..(seconds<10 and '0' or '')..seconds,95,1,round_left<=10 and 8 or 7)
 rectfill(1,10,126,117,0)
 -- Sparse, walkable grass; decorative only, with no gameplay RNG calls.
 for y=20,108,16 do
  for x=12,116,16 do
   if (flr(x/16)+flr(y/16)*3)%5==0 and not wall(x,y,3) then
    line(x-2,y+1,x-3,y-1,3)
    line(x,y+1,x,y-2,3)
    line(x+2,y+1,x+3,y-1,3)
   end
  end
 end
 rect(0,9,127,118,5)
 clip(1,10,126,108)
 for b in all(bricks) do
  if b.hp>0 then
   if b.steel then
    rectfill(b.x,b.y,b.x+7,b.y+7,5)
    rect(b.x,b.y,b.x+7,b.y+7,13)
    line(b.x+1,b.y+1,b.x+5,b.y+1,6)
   else
    rectfill(b.x,b.y,b.x+7,b.y+7,4)
    line(b.x,b.y,b.x+6,b.y,9)
    pset(b.x+2,b.y+3,9) pset(b.x+5,b.y+5,9)
    if b.hp<=1 then
     line(b.x+4,b.y,b.x+3,b.y+3,0)
     line(b.x+3,b.y+3,b.x+5,b.y+6,0)
    end
   end
  end
 end
 for item in all(items) do
  if item.life>60 or clock%8<4 then
   local c=item_colors[item.kind]
   rectfill(item.x-3,item.y-3,item.x+3,item.y+3,1)
   rect(item.x-3,item.y-3,item.x+3,item.y+3,c)
   print(item_codes[item.kind],item.x-1,item.y-2,c)
  end
 end
 for m in all(mines) do if m.life>60 or clock%8<4 then circ(m.x,m.y,2,m.arm>0 and 6 or 8) pset(m.x,m.y,m.arm>0 and 6 or 8) end end
 for t in all(tanks) do draw_tank(t) end
 for s in all(shots) do
  line(s.x,s.y,s.x-(s.vx or dx[s.dir])*2,s.y-(s.vy or dy[s.dir])*2,s.bounces>0 and 13 or 10)
  local radius=s.radius or 0
  if radius==0 then pset(s.x,s.y,7)
  elseif radius==0.5 then
   local bx=flr(s.x-0.5) local by=flr(s.y-0.5)
   rectfill(bx,by,bx+1,by+1,7)
  else circfill(s.x,s.y,1,10) pset(s.x,s.y,7) end
 end
 for i=1,#sparks,2 do
  local s=sparks[i] pset(s.x,s.y,s.c)
 end
 clip()
 for i=1,8 do
  local x=(i-1)*16
  local t=tanks[i]
  rectfill(x,120,x+14,127,0)
  print(score_text(t),x,121,cols[i])
  local maxcd=t.idle>0 and player_dodge_cd or ai_dodge_cd
  local ready=flr(14*(1-min(1,t.ability_cd/maxcd)))
  rectfill(x,127,x+14,127,5)
  if ready>0 then rectfill(x,127,x+ready,127,t.ability_cd==0 and 12 or cols[i]) end
 end
  if round_over then
   local bc,rc
   if team_mode then
    rectfill(17,48,110,76,0)
    bc=cols[winner]
    rc=7
   else
    rectfill(17,48,110,76,1)
    bc=cols[winner]
    rc=#leaders==1 and cols[winner] or 7
   end
   rect(17,48,110,76,bc)
   local result
   if team_mode then
    result=team_win==0 and 'teams tied!' or 'team '..team_win..' wins!'
   else
    result='p'..winner..' wins!'
    if #leaders==8 then result='all tied!'
    elseif #leaders>1 then
     result='tie:'
     for i,id in ipairs(leaders) do result=result..(i>1 and '/' or '')..id end
    end
   end
   print(result,20,54,rc)
   print('next round soon',26,66,7)
  end
end
__sfx__
000200002a340243401d3301732012310000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
000200001c630146200c6100000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
000300002424019230106200961000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
000300001965014650106400c63008620046100000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
00050000180201f020240302b02000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
00070000180301c0301f030240401f020240302b04000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
00030000240302b030300200000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
00030000140301b030200402702000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
000400001f030260302b0403202000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
000200003133025020190100000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000
