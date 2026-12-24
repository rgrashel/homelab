// Loaded only inside the offline fixture. No real API or keys.
import fs from 'node:fs'
import assert from 'node:assert/strict'
assert.equal(process.env.HOME,'/tmp/fixture')
const record=o=>fs.appendFileSync('/tmp/trace',JSON.stringify(o)+'\n')
let seq=100
const peer={type:'message',user:'UP',channel:'C1',ts:'1.1',text:'<@UB> FYI'}
globalThis.WebSocket=class {
  constructor(){
    record({socket:true})
    setTimeout(()=>{
      for(const event of [peer,peer,
        {...peer,ts:'10.1',user:'UR',text:'current time',channel:'D1',channel_type:'im'},
        {...peer,ts:'11.1',user:'UR',text:'question',channel:'D1',channel_type:'im'},
        {...peer,ts:'11.1',user:'UR',text:'question',channel:'D1',channel_type:'im'},
        {...peer,ts:'12.1',text:'<@UB> arithmetic'},
        {...peer,ts:'13.1',text:'<@UB> Please upload these screenshots.'},
        {...peer,ts:'14.1',user:'UR',text:'<@UP> Can you attach screenshots? FYI <!here>'},
        {...peer,ts:'15.1',user:'UR',text:'<@UB> Verify that upload from your side.'},
        {...peer,ts:'6.1',text:'<@UB> urgent outage'},
        {...peer,ts:'2.1',user:'UR',text:'private canary',channel:'D1',channel_type:'im'},
        {...peer,ts:'3.1',user:'UA',text:'urgent outage',channel:'C2'},
        {...peer,ts:'4.1',user:'UA',text:'merged',channel:'C2'},
        {...peer,ts:'16.1',user:'UA',text:'[stop:lead] shirelto/shirelto#2227 paused. Merge conflict.',channel:'C2'},
        {...peer,ts:'17.1',user:'UA',text:'[stop:lead] shirelto/ground-control-v2#252 paused.',channel:'C2'},
        {...peer,ts:'18.1',user:'UA',text:'[failed] shirelto/shirelto dev deployment failed. FYI',channel:'C2'}]){
        this.onmessage({data:JSON.stringify({type:'events_api',payload:{event}})})
      }
    },100)
  }
  send(){}
}
globalThis.fetch=async (url,opts)=>{
  const method=new URL(url).pathname.split('/').pop()
  const args=opts.body&&JSON.parse(opts.body)
  const res=fields=>({ok:true,json:async()=>({ok:true,...fields})})
  if(method==='completions'){
    assert.ok(args.messages[0].content.includes('You are '+process.env.LEAD_NAME+'.'))
    const {text,kind,tz,previous}=JSON.parse(args.messages[1].content)
    if(kind!=='dm')assert.deepEqual(previous,[])
    if(text==='current time')assert.equal(tz,'America/Chicago')
    const action=text.includes('FYI')?'file':text==='merged'?'ignore':text.includes('outage')?'urgent':'request'
    const choice=text==='current time'?{action:'clock'}:text==='question'?{action:'answer',answer:'A private answer.'}:
      text.includes('arithmetic')?{action:'answer',answer:'The result is 533.'}:{action}
    record({action:choice.action})
    return res({choices:[{message:{content:JSON.stringify(choice)}}]})
  }
  if(method==='auth.test')return res({user_id:'UB'})
  if(method==='users.list')return res({members:[
    {id:'UB',name:process.env.LEAD_NAME,is_bot:true},{id:'UR',name:'rgrashel',tz:'America/Chicago'},
    {id:'UP',name:'ground-control-lead',is_bot:true},{id:'UA',name:'watcher',is_bot:true}]})
  if(method==='apps.connections.open')return res({url:'mock'})
  if(method==='users.conversations')return res({channels:[{id:'D1',user:'UR'}]})
  if(method==='conversations.history'){
    const channel=new URL(url).searchParams.get('channel')
    // Simulate a request missed during an outage. Only history supplies it.
    if(channel==='D1')return res({messages:[{ts:'5.1',user:'UR',text:'recovered DM'}]})
    return res({messages:channel==='C1'?[peer,{...peer,ts:'13.1',text:'<@UB> Please upload these screenshots.'}]:[]})
  }
  if(method==='conversations.info')return res({channel:{name:'leads'}})
  if(method==='chat.getPermalink'){
    const params=new URL(url).searchParams
    const channel=params.get('channel')
    return res({permalink:'https://fixture.slack.com/'+channel+'/'+params.get('message_ts')})
  }
  if(method==='chat.postMessage'){record({method,args});return res({ts:(++seq)+'.1'})}
  if(method.startsWith('reactions.')){
    record({method,args})
    // The previous attempt succeeded at Slack but its response was lost.
    if(args.timestamp==='13.1'&&args.name==='white_check_mark')return res({ok:false,error:'already_reacted'})
    if(args.timestamp==='13.1'&&method==='reactions.remove')return res({ok:false,error:'no_reaction'})
    return res({})
  }
  throw Error('Unexpected API '+method)
}
