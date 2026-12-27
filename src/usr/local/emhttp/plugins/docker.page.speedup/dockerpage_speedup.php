<?php
// Idempotent, self-verifying performance patch for the Docker page's live stats.
//
// Target: /usr/local/emhttp/plugins/dynamix.docker.manager/DockerContainers.page
//
// Stock looks up every container's CPU and memory label with its own jQuery class search. Firefox walks the whole
// page for each of those searches, so 150 running containers cost about 300 full page walks on every refresh. The
// patch collects all the labels in one search per refresh, and only writes a label whose value changed.
//
// Safety: writes only if every exact anchor matches exactly once (so it cleanly no-ops on any Unraid build whose code
// differs), and is a no-op if already patched. The caller is expected to `php -l` the result and roll back on failure.
//
// Exit codes: 0 patched, 2 already-patched, 1 anchors-didn't-match (no write), 3 file not readable/writable.
// This file sits in the web-served plugin folder; only apply.sh may run it, never a page request.
if (PHP_SAPI !== 'cli') { http_response_code(404); exit; }
$path = $argv[1] ?? '/usr/local/emhttp/plugins/dynamix.docker.manager/DockerContainers.page';
$c = @file_get_contents($path);
if ($c === false) { fwrite(STDERR, "PATCH_ABORT: cannot read $path\n"); exit(3); }
if (strpos($c, 'dpsLabels') !== false) { echo "ALREADY_PATCHED\n"; exit(2); }

$collect = <<<'JS'
dockerload.on('message', function(msg){
  var dpsLabels = Object.create(null);
  document.querySelectorAll('[class*="cpu-"],[class*="mem-"]').forEach(function(el){
    el.classList.forEach(function(name){ (dpsLabels[name] = dpsLabels[name] || []).push(el); });
  });
  var dpsWrite = function(name, text){
    if (text === undefined) return;
    (dpsLabels[name] || []).forEach(function(el){ if (el.textContent !== text) el.textContent = text; });
  };
  var data = msg.split('\n');
JS;
$fixes = [
  // Fix A: collect every live label once per refresh
  ["dockerload.on('message', function(msg){\n  var data = msg.split('\\n');", $collect],
  // Fix B: CPU labels come from that collection
  ["    \$('.cpu-'+id[0]).text(w1.replace('.','<?=_var(\$display,'number','.,')[0]?>'));",
   "    dpsWrite('cpu-'+id[0], w1.replace('.','<?=_var(\$display,'number','.,')[0]?>'));"],
  // Fix C: and so do the memory labels
  ["    \$('.mem-'+id[0]).text(id[2]);",
   "    dpsWrite('mem-'+id[0], id[2]);"],
];
$n = 0;
foreach ($fixes as [$old, $new]) {
  if (substr_count($c, $old) === 1) { $c = str_replace($old, $new, $c); $n++; }
}
if ($n !== 3) { fwrite(STDERR, "PATCH_ABORT: expected 3 anchors, matched $n (file left untouched)\n"); exit(1); }
if (@file_put_contents($path, $c) === false) { fwrite(STDERR, "PATCH_ABORT: cannot write $path\n"); exit(3); }
echo "PATCHED_OK 3\n";
exit(0);
