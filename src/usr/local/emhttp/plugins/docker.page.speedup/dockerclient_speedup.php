<?php
// Idempotent, self-verifying performance patch for Unraid's Docker page.
//
// Target: /usr/local/emhttp/plugins/dynamix.docker.manager/include/DockerClient.php
//
// What it does (adds two in-request caches; changes NO behaviour):
//   Fix A/B  getTemplates()      -> memoize the per-request template dir listing
//   Fix D/E  getTemplateValue()  -> parse each template XML at most once/request
//
// Runs with the PHP CLI that every Unraid release ships for the webGUI itself, so the patch does not depend on
// python3, which stock Unraid does not include (the earlier dockerclient_speedup.py did).
//
// Safety: writes only if all 4 exact anchors match (so it cleanly no-ops on any Unraid build whose code differs),
// and is a no-op if already patched. The caller is expected to `php -l` the result and roll back on any lint failure.
//
// Exit codes: 0 patched, 2 already-patched, 1 anchors-didn't-match (no write), 3 file not readable/writable.
// This file sits in the web-served plugin folder; only apply.sh may run it, never a page request.
if (PHP_SAPI !== 'cli') { http_response_code(404); exit; }
$path = $argv[1] ??'/usr/local/emhttp/plugins/dynamix.docker.manager/include/DockerClient.php';
$c = @file_get_contents($path);
if ($c === false) { fwrite(STDERR, "PATCH_ABORT: cannot read $path\n"); exit(3); }
if (strpos($c, 'templatesCache') !== false || strpos($c, 'cachedDoc') !== false) { echo "ALREADY_PATCHED\n"; exit(2); }
$fixes = [
  // Fix A: declare getTemplates() memo cache + early return
  ["\tpublic function getTemplates(\$type) {\n\t\tglobal \$dockerManPaths;\n\t\t\$tmpls = \$dirs = [];",
   "\tprivate static \$templatesCache = [];\n\tpublic function getTemplates(\$type) {\n\t\tglobal \$dockerManPaths;\n\t\tif (isset(self::\$templatesCache[\$type])) return self::\$templatesCache[\$type];\n\t\t\$tmpls = \$dirs = [];"],
  // Fix B: populate getTemplates() memo cache before return
  ["\t\tarray_multisort(array_column(\$tmpls,'name'), SORT_NATURAL|SORT_FLAG_CASE, \$tmpls);\n\t\treturn \$tmpls;\n\t}",
   "\t\tarray_multisort(array_column(\$tmpls,'name'), SORT_NATURAL|SORT_FLAG_CASE, \$tmpls);\n\t\tself::\$templatesCache[\$type] = \$tmpls;\n\t\treturn \$tmpls;\n\t}"],
  // Fix D: add per-request XML-parse cache helper before getTemplateValue
  ["\tpublic function getTemplateValue(\$Repository, \$field, \$scope='all',\$name='') {",
   "\tprivate static \$xmlCache = [];\n\tprivate function cachedDoc(\$path) {\n\t\tif (!isset(self::\$xmlCache[\$path])) { \$d = new DOMDocument(); @\$d->load(\$path); self::\$xmlCache[\$path] = \$d; }\n\t\treturn self::\$xmlCache[\$path];\n\t}\n\tpublic function getTemplateValue(\$Repository, \$field, \$scope='all',\$name='') {"],
  // Fix E: use the cache inside getTemplateValue
  ["\t\t\t\$doc = new DOMDocument();\n\t\t\t\$doc->load(\$file['path']);",
   "\t\t\t\$doc = \$this->cachedDoc(\$file['path']);"],
];
$n = 0; $orig = $c;
foreach ($fixes as [$old, $new]) {
  $pos = strpos($c, $old);
  if ($pos !== false) { $c = substr_replace($c, $new, $pos, strlen($old)); $n++; }
}
if ($n !== 4 || $c === $orig) { fwrite(STDERR, "PATCH_ABORT: expected 4 anchors, matched $n (file left untouched)\n"); exit(1); }
if (@file_put_contents($path, $c) === false) { fwrite(STDERR, "PATCH_ABORT: cannot write $path\n"); exit(3); }
echo "PATCHED_OK 4\n";
exit(0);
