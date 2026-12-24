// Trusted UserPromptSubmit context is constant. No Slack-supplied content.
import {database as file} from './profile.mjs'
import fs from 'node:fs'
import {DatabaseSync} from 'node:sqlite'
let notice=false
try {
  if(fs.existsSync(file)){
    const db=new DatabaseSync(file,{readOnly:true})
    notice=db.prepare("SELECT 1 FROM events WHERE work='open' OR state!='processed' LIMIT 1").get()
    db.close()
  }else notice=true
}catch{notice=true}
if(notice) console.log(JSON.stringify({hookSpecificOutput:{hookEventName:'UserPromptSubmit',
  additionalContext:'Check lead-slack pending for outstanding work or a delivery failure. Keep the active request first. Review the original before acting.'}}))
