/* Unraid Docker Page Speedup: search box that narrows the Docker container list.
 *
 * apply.sh injects a single <script src> for this file into DockerContainers.page,
 * so all of the behaviour lives here rather than in the patched stock file.
 * Filtering is client-side on the already-rendered rows: no extra requests, and
 * nothing about how the list is built or refreshed changes.
 */
(function () {
  'use strict';

  var HIDDEN = 'dps-filtered-out';
  var list, input, clear, count;

  // Text for matching: text nodes joined with spaces. The cells render fields as
  // adjacent inline nodes ("plex<br>started"), and plain textContent would join
  // them into "plexstarted", letting a term match across a field boundary.
  function textOf(el) {
    var walker = document.createTreeWalker(el, NodeFilter.SHOW_TEXT, null);
    var parts = [];
    while (walker.nextNode()) parts.push(walker.currentNode.nodeValue);
    return parts.join(' ').toLowerCase();
  }

  function apply() {
    var terms = input.value.toLowerCase().split(/\s+/).filter(Boolean);
    var rows = list.children;
    var total = 0, shown = 0;

    for (var i = 0; i < rows.length; i++) {
      var row = rows[i];
      if (row.tagName !== 'TR') continue;
      // The first cell carries a container's identity: name, state, container ID,
      // base image and author. Orphan-image rows have no such cell, so match those
      // on the whole row instead.
      var cell = row.querySelector('td.ct-name');
      var hay = textOf(cell || row);
      if (!hay.trim()) continue;   // the empty placeholder row, before the list loads
      var hit = true;
      for (var t = 0; t < terms.length; t++) {
        if (hay.indexOf(terms[t]) === -1) { hit = false; break; }
      }
      // Orphan-image rows are filtered along with the rest, but the tally counts
      // containers only: a list of 33 containers reading "of 106" is just confusing.
      if (cell) { total++; if (hit) shown++; }
      if (hit) row.classList.remove(HIDDEN); else row.classList.add(HIDDEN);
      // The Basic/Advanced switch toggles rows by their computed visibility, so
      // rows hidden by the filter come out of a toggle with the wrong inline
      // display. Re-assert the view mode here: an inline 'table-row' shows an
      // advanced row, no inline style lets the stock '.advanced{display:none}' hide it.
      if (row.classList.contains('advanced')) {
        row.style.display = advancedView() ? 'table-row' : '';
      }
    }

    clear.style.display = terms.length ? '' : 'none';
    count.textContent = terms.length ? shown + ' of ' + total : '';
  }

  function advancedView() {
    return /(^|; ?)docker_listview_mode=advanced(;|$)/.test(document.cookie);
  }

  // The page-title bar of this tab: the nearest 'div.title' before the table in
  // document order. Newer Unraid wraps the table in a div.TableContainer, so the
  // walk climbs ancestors, checking the preceding siblings at each level. Other
  // tabs on the Docker page have a title bar of their own, so a document-wide
  // lookup would find the wrong one. Tabbed mode renders no title bar at all.
  function title(table) {
    for (var el = table; el && el !== document.body; el = el.parentElement) {
      for (var sib = el.previousElementSibling; sib; sib = sib.previousElementSibling) {
        if (sib.classList && sib.classList.contains('title')) return sib;
      }
    }
    return null;
  }

  function init() {
    list = document.getElementById('docker_list');
    var table = document.getElementById('docker_containers');
    if (!list || !table || document.getElementById('dps-search')) return;

    var css = document.createElement('style');
    // !important because the Basic/Advanced view switch sets an inline display on
    // some of the same rows, which would otherwise un-hide filtered-out ones.
    css.textContent =
      '#docker_list tr.' + HIDDEN + '{display:none !important}' +
      // the box sits in the page-title bar, so it opts out of that bar's type styling
      '#dps-search{display:inline-block;vertical-align:middle;margin-left:24px;' +
        'font-size:1.2rem;letter-spacing:normal;white-space:nowrap}' +
      '#dps-search input{width:200px;height:22px;padding:1px 6px;font-size:1.2rem;vertical-align:middle}' +
      '#dps-search .dps-icon{margin:0 6px 0 0;opacity:.65;vertical-align:middle;font-size:1.4rem}' +
      '#dps-search-clear{margin-left:6px}' +
      '#dps-search-count{margin-left:8px;opacity:.65;vertical-align:middle}';
    document.head.appendChild(css);

    var bar = document.createElement('div');
    bar.id = 'dps-search';
    bar.innerHTML =
      '<i class="fa fa-search dps-icon"></i>' +
      '<input type="text" id="dps-search-input" placeholder="Search containers" autocomplete="off" spellcheck="false">' +
      '<i class="fa fa-times dps-icon hand" id="dps-search-clear" title="Clear" style="display:none"></i>' +
      '<span id="dps-search-count"></span>';
    // Right of the page title, in the same header bar. The fallback (tabbed mode
    // has no title bar) sits above the table but outside div.TableContainer, whose
    // horizontal scroll would otherwise carry the box off-screen on narrow windows.
    var header = title(table);
    if (header) {
      var label = header.querySelector('span.left');
      header.insertBefore(bar, label ? label.nextSibling : null);
    } else {
      var outer = table.closest('.TableContainer') || table;
      outer.parentNode.insertBefore(bar, outer);
    }

    input = document.getElementById('dps-search-input');
    clear = document.getElementById('dps-search-clear');
    count = document.getElementById('dps-search-count');

    input.addEventListener('input', apply);
    input.addEventListener('keydown', function (e) {
      if (e.key === 'Escape') { input.value = ''; apply(); }
    });
    clear.addEventListener('click', function () { input.value = ''; input.focus(); apply(); });

    // The page rebuilds the whole tbody on every list refresh, which drops the
    // hidden markers, so re-filter whenever the rows are replaced.
    new MutationObserver(function () { if (input.value) apply(); }).observe(list, {childList: true});
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', init);
  } else {
    init();
  }
})();
