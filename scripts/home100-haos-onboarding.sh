#!/bin/sh
# Native Core HTTP/WebSocket APIs on the selected guest. No custom Python.
# Only JSON stdin carries credentials; no secret is printed or put in argv.
set -eu
umask 077
work=$(mktemp -d /run/dh-ha100-onboarding.XXXXXX)
phase=input
changed=0
pid=
token_active=0
cleanup() {
  rc=$?
  trap - EXIT
  if [ -n "$pid" ]; then
    exec 3>&- || :
    kill "$pid" 2>/dev/null || :
    wait "$pid" 2>/dev/null || :
  fi
  if [ -s "$work/refresh" ] && [ -n "${base:-}" ]; then
    curl -fsS --max-time 10 --data-urlencode "token@$work/refresh" "$base/auth/revoke" >/dev/null 2>&1 || :
  fi
  rm -rf "$work"
  if [ "$rc" -ne 0 ]; then
    printf 'HOME100_ONBOARDING=FAIL stage=%s\n' "$phase"
  fi
  exit "$rc"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
cat > "$work/input"
mode=$(jq -r '.mode // "onboarding"' "$work/input")
case "$mode" in
  onboarding) jq -e '.profile.owner_username != "serzhan_admin" and (.owner_password|length)>=8 and (.admin_password|length)>=8' "$work/input" >/dev/null ;;
  proxy_prepare|proxy_promote) jq -e '(.admin_password|length)>=8 and (.proxy | split("/") | length==2 and .[1]=="32" and (.[0] | split(".") | length==4 and all(.[]; length>0 and (explode | all(.[]; .>=48 and .<=57)) and (tonumber>=0 and tonumber<=255))))' "$work/input" >/dev/null ;;
  test_backup) jq -e '(.admin_password|length)>=8' "$work/input" >/dev/null ;;
  home_backup) jq -e '(.admin_password|length)>=8 and (.backup_password|length)>=8' "$work/input" >/dev/null ;;
  settings) jq -e '(.admin_password|length)>=8 and (.internal_url|startswith("http://")) and .radius==100 and .time_zone=="Asia/Almaty"' "$work/input" >/dev/null ;;
  *) exit 1 ;;
esac
port=$(ha core info --raw-json | jq -er '.data.port')
case "$port" in ''|*[!0-9]*) exit 1;; esac
base="http://127.0.0.1:$port"
client="$base/"
owner=$(jq -r '.profile.owner_username // ""' "$work/input")
phase=status
status=$(curl -sS --max-time 15 -o "$work/status" -w '%{http_code}' "$base/api/onboarding")
if [ "$status" = 200 ]; then
  jq -e 'type=="array" and ([.[].step]|sort)==["analytics","core_config","integration","user"]' "$work/status" >/dev/null
elif [ "$status" = 404 ]; then
  printf '[{"step":"user","done":true},{"step":"core_config","done":true},{"step":"analytics","done":true},{"step":"integration","done":true}]' > "$work/status"
else
  exit 1
fi
pending() {
  jq -e --arg step "$1" 'any(.[]; .step==$step and .done==false)' "$work/status" >/dev/null
}
post() {
  curl -fsS --max-time 25 -H 'Content-Type: application/json' --data-binary "@$work/body" "$base$1" > "$work/http"
}
auth_post() {
  { printf 'header = "Authorization: Bearer '; cat "$work/access"; printf '"\n'; } |
    curl -fsS --config - --max-time 45 -H 'Content-Type: application/json' --data-binary "@$work/body" "$base$1" > "$work/http"
}
exchange() {
  jq -rj "$1" "$work/http" > "$work/code"
  test -s "$work/code"
  curl -fsS --max-time 15 --data-urlencode "client_id=$client" --data-urlencode grant_type=authorization_code --data-urlencode "code@$work/code" "$base/auth/token" > "$work/tokens"
  jq -erj '.access_token' "$work/tokens" > "$work/access"
  jq -erj '.refresh_token' "$work/tokens" > "$work/refresh"
}
login() {
  jq -n --arg client "$client" '{client_id:$client,redirect_uri:$client,handler:["homeassistant",null]}' > "$work/body"
  post /auth/login_flow
  flow=$(jq -er '.flow_id' "$work/http")
  case "$flow" in ''|*[!a-zA-Z0-9]*) exit 1;; esac
  jq --arg client "$client" --arg account "$1" 'if $account=="owner" then {client_id:$client,username:.profile.owner_username,password:.owner_password} else {client_id:$client,username:"serzhan_admin",password:.admin_password} end' "$work/input" > "$work/body"
  post "/auth/login_flow/$flow"
  jq -e '.type=="create_entry"' "$work/http" >/dev/null
  exchange '.result'
}
close_ws() {
  exec 3>&-
  wait "$pid" 2>/dev/null || :
  pid=
}
revoke() {
  curl -fsS --max-time 10 --data-urlencode "token@$work/refresh" "$base/auth/revoke" >/dev/null
  rm -f "$work/refresh" "$work/access" "$work/tokens"
}
# Core already includes its WebSocket CLI. Keep stdin open until actual response,
# strip only terminal decoration and select the exact response ID.
wait_message() {
  n=0
  while [ "$n" -lt 25 ]; do
    if sed -n 's/^.*< \({.*}\)$/\1/p' "$work/wsout" | jq -ce "$1" > "$work/reply.tmp" 2>/dev/null && [ -s "$work/reply.tmp" ]; then
      tail -n 1 "$work/reply.tmp" > "$work/reply"
      return 0
    fi
    kill -0 "$pid" 2>/dev/null || return 1
    n=$((n+1))
    sleep 1
  done
  return 1
}
open_ws() {
  rm -f "$work/wsin"
  mkfifo "$work/wsin"
  : > "$work/wsout"
  docker exec -i homeassistant websockets "ws://127.0.0.1:$port/api/websocket" < "$work/wsin" > "$work/wsout" 2> "$work/wserr" &
  pid=$!
  exec 3>"$work/wsin"
  wait_message 'select(.type=="auth_required")'
  jq -nc --rawfile token "$work/access" '{type:"auth",access_token:$token}' >&3
  wait_message 'select(.type=="auth_ok" or .type=="auth_invalid")'
  jq -e '.type=="auth_ok"' "$work/reply" >/dev/null
  wsid=0
}
ws() {
  wsid=$((wsid+1))
  jq -c --argjson id "$wsid" '.+{id:$id}' "$work/command" >&3
  wait_message "select(.id==$wsid and .type==\"result\")"
  jq -e '.success==true' "$work/reply" >/dev/null
}
if [ "$mode" = test_backup ] || [ "$mode" = home_backup ]; then
  phase=backup_login
  login admin
  open_ws
  phase=backup_agents
  printf '{"type":"backup/agents/info"}' > "$work/command"
  ws
  jq -e 'any(.result.agents[]; .agent_id=="hassio.local")' "$work/reply" >/dev/null
  if [ "$mode" = home_backup ]; then
    mount_agent=hassio.Backups
  else
    mount_agent=hassio.Backups_test
  fi
  jq -e --arg agent "$mount_agent" 'any(.result.agents[]; .agent_id==$agent)' "$work/reply" >/dev/null
  jq --arg agent "$mount_agent" '[.result.agents[].agent_id | select(.=="hassio.local" or .==$agent)] | sort' "$work/reply" > "$work/agents"
  phase=backup_read
  printf '{"type":"backup/config/info"}' > "$work/command"
  ws
  jq -e --arg agent "$mount_agent" 'all(.result.config.create_backup.agent_ids[]; .=="hassio.local" or .==$agent)' "$work/reply" >/dev/null
  # HOME uses a dedicated recovery key kept separately in Semaphore.
  jq --slurpfile ids "$work/agents" --slurpfile input "$work/input" --arg mode "$mode" -n '
    {type:"backup/config/update",automatic_backups_configured:true,
     create_backup:{agent_ids:$ids[0],password:(if $mode=="home_backup" then $input[0].backup_password else null end)},
     agents:($ids[0]|map({key:.,value:{protected:($mode=="home_backup"),retention:null}})|from_entries),
     retention:{days:10,copies:null},schedule:{recurrence:"daily",days:[],time:"04:45:00"}}
    | if $mode=="home_backup" then .create_backup += {include_all_addons:true,include_database:true,include_folders:["media","share","ssl"]} else . end' > "$work/desired"
  backup_matches() {
    jq -e --slurpfile desired "$work/desired" ' .result.config as $c | $desired[0] as $d | $c.automatic_backups_configured==$d.automatic_backups_configured and ($c.create_backup.agent_ids|sort)==$d.create_backup.agent_ids and $c.create_backup.password==$d.create_backup.password and (if $d.create_backup.include_all_addons==true then $c.create_backup.include_all_addons==true and $c.create_backup.include_database==true and ($c.create_backup.include_folders|sort)==($d.create_backup.include_folders|sort) else true end) and $c.retention==$d.retention and $c.schedule==$d.schedule and all($d.agents|keys[]; $c.agents[.]==$d.agents[.]) and $c.next_automatic_backup!=null' "$work/reply" >/dev/null
  }
  if ! backup_matches; then
    phase=backup_update
    cp "$work/desired" "$work/command"
    ws
    changed=1
  fi
  phase=backup_verify
  printf '{"type":"backup/config/info"}' > "$work/command"
  ws
  backup_matches
  next=$(jq -r '.result.config.next_automatic_backup' "$work/reply")
  smb=$(jq -r --arg agent "$mount_agent" 'if index($agent) then "PASS" else "PENDING" end' "$work/agents")
  close_ws
  revoke
  printf 'HOME100_BACKUP=PASS SMB=%s next=%s changed=%s\n' "$smb" "$next" "$changed"
  exit 0
fi
if [ "$mode" = settings ]; then
  phase=settings_login
  login admin
  open_ws
  phase=settings_read
  printf '{"type":"get_config"}' > "$work/command"
  ws
  jq '.result | {internal_url,radius,time_zone}' "$work/reply" > "$work/current"
  jq '{internal_url,radius,time_zone}' "$work/input" > "$work/desired"
  if ! jq -e --slurpfile desired "$work/desired" '.==$desired[0]' "$work/current" >/dev/null; then
    phase=settings_update
    jq '.+{type:"config/core/update"}' "$work/desired" > "$work/command"
    ws
    changed=1
  fi
  phase=settings_verify
  printf '{"type":"get_config"}' > "$work/command"
  ws
  jq -e --slurpfile desired "$work/desired" '(.result | {internal_url,radius,time_zone})==$desired[0]' "$work/reply" >/dev/null
  close_ws
  revoke
  printf 'HOME100_SETTINGS=PASS changed=%s\n' "$changed"
  exit 0
fi
if [ "$mode" != onboarding ]; then
  phase=proxy_login
  login admin
  open_ws
  phase=proxy_read
  printf '{"type":"http/config"}' > "$work/command"
  ws
  cp "$work/reply" "$work/config"
  proxy=$(jq -er '.proxy' "$work/input")
  # Preserve every other confirmed setting. Only add the exact PVE /32.
  jq --arg proxy "$proxy" '.result.stable | del(.created_at,.error,.error_message) | .use_x_forwarded_for=true | .trusted_proxies=((.trusted_proxies // []) + [$proxy] | unique) ' "$work/config" > "$work/desired"
  jq -e '.server_port==80' "$work/desired" >/dev/null
  if jq -e '.result.pending != null' "$work/config" >/dev/null; then
    phase=proxy_pending
    # Never replace or confirm an unrelated pending UI change.
    jq -e --slurpfile desired "$work/desired" '(.result.pending|del(.created_at,.error,.error_message))==$desired[0] and .result.pending.error==null' "$work/config" >/dev/null
    if [ "$mode" = proxy_promote ]; then
      jq -e '.result.active_config_type=="pending"' "$work/config" >/dev/null
      phase=proxy_promote
      printf '{"type":"http/config/promote"}' > "$work/command"
      ws
      printf '{"type":"http/config"}' > "$work/command"
      ws
      jq -e --slurpfile desired "$work/desired" '.result.pending==null and .result.active_config_type=="stable" and (.result.stable|del(.created_at,.error,.error_message))==$desired[0]' "$work/reply" >/dev/null
      close_ws
      revoke
      printf 'HOME100_PROXY=PASS changed=1\n'
    else
      close_ws
      revoke
      printf 'HOME100_PROXY=TRIAL changed=0\n'
    fi
    exit 0
  fi
  if jq -e --slurpfile desired "$work/desired" '(.result.stable|del(.created_at,.error,.error_message))==$desired[0]' "$work/config" >/dev/null; then
    close_ws
    revoke
    printf 'HOME100_PROXY=PASS changed=0\n'
    exit 0
  fi
  test "$mode" = proxy_prepare
  phase=proxy_configure
  jq '{type:"http/config/configure",config:.}' "$work/desired" > "$work/command"
  ws
  jq -e '.result.restart==true' "$work/reply" >/dev/null
  close_ws
  # Core may already have restarted; cleanup also tries revocation.
  n=0
  until curl -fsS --max-time 4 --data-urlencode "token@$work/refresh" "$base/auth/revoke" >/dev/null 2>&1; do
    n=$((n+1))
    test "$n" -lt 40
    sleep 2
  done
  rm -f "$work/refresh" "$work/access" "$work/tokens"
  printf 'HOME100_PROXY=TRIAL changed=1\n'
  exit 0
fi
phase=owner_login
if pending user; then
  phase=create_owner
  jq --arg client "$client" '{name:.profile.owner_name,username:.profile.owner_username,password:.owner_password,language:.profile.language,client_id:$client}' "$work/input" > "$work/body"
  post /api/onboarding/users
  exchange '.auth_code'
  changed=1
else
  login owner
fi
phase=verify_owner
open_ws
printf '{"type":"auth/current_user"}' > "$work/command"
ws
jq -e '.result.is_owner==true' "$work/reply" >/dev/null
if pending core_config; then
  phase=core_config
  jq '.profile|{type:"config/core/update",location_name:.home_name,language,country,currency,time_zone,latitude,longitude,elevation,unit_system}' "$work/input" > "$work/command"
  ws
  printf '{}' > "$work/body"
  auth_post /api/onboarding/core_config
  changed=1
fi
if pending analytics; then
  phase=analytics
  printf '{"type":"analytics/preferences","preferences":{"base":false,"diagnostics":false,"usage":false,"statistics":false,"snapshots":false}}' > "$work/command"
  ws
  printf '{}' > "$work/body"
  auth_post /api/onboarding/analytics
  changed=1
fi
if pending integration; then
  phase=integration
  jq -n --arg client "$client" '{client_id:$client,redirect_uri:$client}' > "$work/body"
  auth_post /api/onboarding/integration
  changed=1
fi
phase=admin_list
printf '{"type":"config/auth/list"}' > "$work/command"
ws
jq -e --arg owner "$owner" 'any(.result[]; .username==$owner and .is_owner==true and .is_active==true)' "$work/reply" >/dev/null
if ! jq -e 'any(.result[]; .username=="serzhan_admin")' "$work/reply" >/dev/null; then
  phase=create_admin
  # Resume only an exact uncredentialed administrator created by this workflow.
  jq '[.result[]|select(.name=="Serzhan Admin" and .username==null and .is_owner==false and .system_generated==false and .group_ids==["system-admin"] and (.credentials|length)==0)]' "$work/reply" > "$work/orphans"
  count=$(jq length "$work/orphans")
  if [ "$count" = 0 ]; then
    printf '{"type":"config/auth/create","name":"Serzhan Admin","group_ids":["system-admin"],"local_only":false}' > "$work/command"
    ws
    jq -er '.result.user.id' "$work/reply" > "$work/adminid"
  elif [ "$count" = 1 ]; then
    jq -er '.[0].id' "$work/orphans" > "$work/adminid"
  else
    exit 1
  fi
  jq --arg id "$(cat "$work/adminid")" '{type:"config/auth_provider/homeassistant/create",user_id:$id,username:"serzhan_admin",password:.admin_password}' "$work/input" > "$work/command"
  ws
  changed=1
fi
phase=verify_accounts
printf '{"type":"config/auth/list"}' > "$work/command"
ws
jq -e --arg owner "$owner" 'any(.result[]; .username==$owner and .is_owner==true and .is_active==true) and any(.result[]; .username=="serzhan_admin" and .is_owner==false and .is_active==true and (.group_ids|index("system-admin")!=null))' "$work/reply" >/dev/null
close_ws
revoke
phase=verify_admin_login
login admin
open_ws
printf '{"type":"auth/current_user"}' > "$work/command"
ws
jq -e '.result.is_owner==false' "$work/reply" >/dev/null
close_ws
revoke
phase=verify_onboarding
status=$(curl -sS --max-time 15 -o "$work/final" -w '%{http_code}' "$base/api/onboarding")
if [ "$status" = 200 ]; then
  jq -e 'type=="array" and length==4 and all(.[];.done==true)' "$work/final" >/dev/null
else
  test "$status" = 404
fi
printf 'HOME100_ONBOARDING=PASS changed=%s\n' "$changed"
