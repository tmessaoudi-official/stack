# bin/lib/env-installed/rows.jq — the row logic of bin/env-installed.sh (pinned vs installed).
# Inputs (--slurpfile, each wrapped in a one-element array): services {name, services:{svc:{env}}},
# dotenv {VAR: value}, states {svc: {expected, label, state}}, markers {name: {content, artifact}},
# errors [token], successes [token], tools [{loc, marker, var, transform}],
# unchecked [{loc, reason, marker}], args {VAR: [svc]}; --argjson have_states 0|1.

# One entry per setup-mode manager: marker <rt>.<label>, label = <as> or else the version var.
def managers: {
  PHPBREW: {rt: "php",     as: "PHP_VERSION_AS",     want: "PHP_VERSION_NAME", label_fallback: null,             prefix: "PHP",    match: "exact"},
  NVM:     {rt: "node",    as: "NODE_VERSION_AS",    want: "NODE_VERSION",     label_fallback: "NODE_VERSION",   prefix: "NODE",   match: "exact"},
  SDKMAN:  {rt: "java",    as: "JAVA_VERSION_AS",    want: "JAVA_VERSION",     label_fallback: "JAVA_VERSION",   prefix: "SDKMAN", match: "exact"},
  PYENV:   {rt: "python",  as: "PYTHON_VERSION_AS",  want: "PYTHON_VERSION",   label_fallback: "PYTHON_VERSION", prefix: "PYTHON", match: "prefix"},
  RBENV:   {rt: "ruby",    as: "RUBY_VERSION_AS",    want: "RUBY_VERSION",     label_fallback: "RUBY_VERSION",   prefix: "RUBY",   match: "prefix"},
  FVM:     {rt: "flutter", as: "FLUTTER_VERSION_AS", want: "FLUTTER_VERSION",  label_fallback: "FLUTTER_VERSION", prefix: null,    match: "exact"}
};
def nonempty: . != null and . != "";

$services[0].services as $svcs
| $markers[0] as $mk
| $states[0] as $st
| $errors[0] as $err
| $successes[0] as $ok

# ── expectations: {marker, want, service, kind, match, source} ─────────────────────
| ([ $svcs | to_entries[] | .key as $svc | .value.env as $env
     | managers | to_entries[] | .key as $mgr | .value as $m
     | select($env[$mgr + "_MODE"] == "setup")
     | ($env[$m.as] // (if $m.label_fallback then $env[$m.label_fallback] else null end) // "") as $label
     | select($label | nonempty)
     | ($m.rt + "." + $label) as $base
     | ( {marker: $base, want: ($env[$m.want] // ""), service: $svc, kind: "runtime", match: $m.match, source: "service", owner: $base},
         (if $m.rt == "php" and $label == "edge"
          then {marker: "php.edge.build", want: ($env.PHP_VERSION // ""), service: $svc, kind: "runtime", match: "exact", source: "service", owner: $base}
          else empty end),
         (if $m.prefix then
            $env | to_entries[]
            | (.key | capture("^" + $m.prefix + "_INSTALL_PACKAGE_(?<slot>.+)_VERSION$")) as $c
            | ($env[$m.prefix + "_CONFIG_PACKAGE_" + $c.slot + "_NAME"] // "") as $name
            | select(($name | nonempty) and $name != "dummy" and (.value | nonempty))
            | {marker: ($base + ".pkg." + ($c.slot | ascii_downcase)), want: .value, service: $svc,
               kind: "slot", match: "exact", source: "service", owner: $base}
          else empty end) )
   ]) as $structural

| ([ $structural[] | select(.kind == "runtime" and (.marker | test("\\.build$") | not)) | .owner ] | unique) as $owners

| ([ $tools[0] | group_by(.marker + "\u0000" + .var)[] | .[0] as $t
     | [ $svcs | to_entries[] | select(.value.env | has($t.var)) | .key ] as $carriers
     | if ($carriers | length) > 0 then
         $carriers[] as $svc
         | {marker: $t.marker, want: ($svcs[$svc].env[$t.var] | if $t.transform == "#v" then sub("^v"; "") else . end),
            service: $svc, kind: "tool", match: "exact", source: "service", var: $t.var}
       else
         ([ ($args[0][$t.var] // [])[] | . as $x | select($svcs | has($x)) ] | first) as $img
         | if $img then
             {marker: $t.marker, want: (($dotenv[0][$t.var] // "") | if $t.transform == "#v" then sub("^v"; "") else . end),
              service: $img, kind: "tool", match: "exact", source: "image", var: $t.var}
           else {inactive: true, marker: $t.marker, var: $t.var, loc: $t.loc} end
       end ]) as $toolexp

| ($structural + [ $toolexp[] | select(.inactive | not) ]) as $expected

# ── per-service state ─────────────────────────────────────────────────────────────
| def svc_state($svc):
    ($svcs[$svc].env.GLOBAL_STACK_ERROR_TOKEN // "") as $tok
    | ($st[$svc] // null) as $s
    | { failed: (($tok | nonempty) and ($err | index($tok)) != null),
        recreate: ($have_states == 1 and ($s == null or $s.label == "-" or $s.expected != $s.label)),
        installing: ($have_states == 1 and $s != null and $s.state == "running" and ($tok | nonempty)
                     and ($ok | index($tok)) == null) };

  def matches($c; $e): $c == $e.want or ($e.match == "prefix" and ($c | startswith($e.want + ".")));

# ── rows ──────────────────────────────────────────────────────────────────────────
  ([ $expected | group_by(.marker)[] | . as $group | $group[0] as $e
     | ($mk[$e.marker] // null) as $have
     | ($group | map(.want) | unique) as $wants
     | ($group | map(.service) | unique | join(",")) as $service
     | (reduce ($group | map(.service) | unique)[] as $s ({failed: false, recreate: false, installing: false};
          svc_state($s) as $x | {failed: (.failed or $x.failed), recreate: (.recreate or $x.recreate),
                                 installing: (.installing or $x.installing)})) as $state
     | { marker: $e.marker, kind: $e.kind, pinned: ($wants | join(" | ")), installed: ($have.content // null),
         service: $service, source: $e.source }
     + ( if ($wants | length) > 1 then {status: "CONFLICT", action: "make the services agree on one value"}
         elif $have == null then
           if $state.failed then {status: "FAILED", action: "read the service log (make log-follow-<svc>)"}
           elif $state.installing then {status: "INSTALLING", action: "wait"}
           elif $state.recreate then {status: "PENDING-RECREATE", action: "make up"}
           else {status: "MISSING", action: "restart the service"} end
         elif (matches($have.content; $e) | not) then
           if $state.failed then {status: "FAILED", action: "read the service log (make log-follow-<svc>)"}
           elif $state.installing then {status: "INSTALLING", action: "wait"}
           elif $e.source == "image" then {status: "PENDING-REBUILD", action: "rebuild the image, then make up"}
           elif $state.recreate then {status: "PENDING-RECREATE", action: "make up"}
           else {status: "PENDING-RESTART", action: "make restart-\($e.service)"} end
         elif $have.artifact == "no" then {status: "BROKEN", action: "marker says installed, artifact missing: remove the marker, restart"}
         else {status: "OK", action: ""} end ) ]) as $rows0

| ([ $expected[].marker ] | unique) as $claimed
| ([ $unchecked[0][] | select(.marker | nonempty) ] | group_by(.marker) | map(.[0])) as $unch
| ([ $toolexp[] | select(.inactive) ] | group_by(.marker) | map({marker: .[0].marker, var: .[0].var, loc: .[0].loc})) as $inactive
| ([ ["php","node","java","python","ruby","flutter"][] ]) as $rts

| ($rows0
   + [ $unch[] | . as $u | select(($claimed | index($u.marker)) == null) | select($mk[$u.marker] != null)
       | {marker: $u.marker, kind: "tool", pinned: null, installed: ($mk[$u.marker].content // null), service: null,
          source: null, status: "UNCHECKED", action: "composite gate (\($u.reason)) at \($u.loc)"} ]
   + [ $mk | to_entries[] | .key as $n
       | select(($claimed | index($n)) == null)
       | select(([ $unch[].marker ] | index($n)) == null)
       | ([ $inactive[] | select(.marker == $n) ] | first) as $ina
       | if $ina then
           {marker: $n, kind: "orphan", pinned: null, installed: .value.content, service: null, source: null,
            status: "ORPHAN", action: "no enabled service carries \($ina.var) (service disabled?)"}
         elif ([ $rts[] as $r | $n | startswith($r + ".") ] | any)
         then {marker: $n, kind: "orphan", pinned: null, installed: .value.content, service: null, source: null,
               status: "ORPHAN", action: "no enabled service expects it (slot emptied or service disabled)"}
         else {marker: $n, kind: "unclaimed", pinned: null, installed: .value.content, service: null, source: null,
               status: "UNCLAIMED", action: "no gate site writes it"} end ]
  ) as $rows

| def rank: {"BROKEN":0,"FAILED":1,"CONFLICT":2,"MISSING":3,"PENDING-REBUILD":4,"PENDING-RECREATE":5,"PENDING-RESTART":6,
             "INSTALLING":7,"ORPHAN":8,"UNCLAIMED":9,"UNCHECKED":10,"OK":11}[.] // 99;
  { project: $services[0].name,
    rows: ($rows | sort_by((.status | rank), .marker)),
    inactive: $inactive,
    unchecked_sites: $unchecked[0],
    summary: ([[ "OK","BROKEN","FAILED","CONFLICT","MISSING","PENDING-REBUILD","PENDING-RECREATE","PENDING-RESTART",
                "INSTALLING","ORPHAN","UNCLAIMED","UNCHECKED" ][] as $s
              | {key: $s, value: ([ $rows[] | select(.status == $s) ] | length)}] | from_entries) }
