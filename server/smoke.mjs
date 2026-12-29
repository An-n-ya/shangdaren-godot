// node smoke.mjs [wss://host/shangdaren/v1]
import assert from 'node:assert/strict'
const url=process.argv[2] || 'ws://127.0.0.1:17846/shangdaren/v1'
const sleep=ms=>new Promise(resolve=>setTimeout(resolve,ms))
async function until(check){
  for(let n=0;n<400;n++){if(check())return;await sleep(50)}
  throw Error('timeout')
}
async function connect(op,room,key=crypto.randomUUID().replaceAll('-','').repeat(2)){
  const ws=new WebSocket(url)
  const send=value=>ws.send(JSON.stringify(value))
  const p={ws,key,send}
  ws.onopen=()=>send({op,room,key,name:'茶友'})
  const timer=setInterval(()=>send({op:'ping'}),5000)
  ws.onclose=()=>clearInterval(timer)
  ws.onmessage=({data})=>{
    const m=JSON.parse(data)
    assert(!m.error,m.error)
    if(!m.room)return
    if(m.game&&!m.game.result){
      for(const h of m.game.hands.slice(1))assert.equal(h.tiles.length,0)
      if(m.game.event?.[0]==='draw'&&m.game.event[1])assert.equal(m.game.event[2],-1)
    }
    p.state=m
  }
  await until(()=>p.state)
  return p
}
async function run(n){
  const clients=[await connect('create')]
  const id=clients[0].state.room
  for(let i=1;i<n;i++)clients.push(await connect('join',id))
  async function start(round){
    for(const p of clients.slice(1))p.send({op:'ready',ready:true,round})
    await until(()=>clients[0].state.players.slice(1,n).every(p=>p?.ready))
    clients[0].send({op:'ready',round})
    await until(()=>clients.every(p=>p.state.round===round+1))
  }
  if(n===2){
    for(const bot of [0,1,2,3,5,4]){
      clients[0].send({op:'bot',bot})
      await until(()=>clients.every(p=>p.state.bot===bot))
    }
  }
  await start(0)
  const first=clients[0]
  first.ws.close()
  await until(()=>clients[1].state.players[2]?.away)
  clients[0]=await connect('resume',id,first.key)
  assert.deepEqual(first.state.game.hands[0],clients[0].state.game.hands[0])
  while(!clients.every(p=>p.state.game?.result)){
    for(const p of clients){
      const {step,game}=p.state
      if(p.last===step || !game.actions.length)continue
      p.last=step
      p.send({op:'play',step,code:game.actions[0][2]})
    }
    await sleep(60)
  }
  assert(clients.every(p=>p.state.game.result.hu===clients[0].state.game.result.hu))
  console.log(n,'players',clients[0].state.step,'steps',clients[0].state.game.result)
  await start(1)
  for(const p of clients)p.send({op:'leave'})
  await until(()=>clients.every(p=>p.ws.readyState===3))
  console.log(n,'rematch OK')
}
await Promise.all([run(2),run(3)])
