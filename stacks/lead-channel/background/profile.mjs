import os from 'node:os'

// The managed unit, prompt hook and MCP client select the profile, never
// the contents of a Slack message. The original Tasmania client had no flag.
export const lead=process.env.LEAD_SLACK_PROFILE ?? 'lab-lead'
if(!['lab-lead','shirelto-lead'].includes(lead))throw Error('Unknown Slack reader profile')
export const state=os.homedir()+'/.local/share/lead-channel/'+lead+'-state'
export const database=state+'/tasks.sqlite'
