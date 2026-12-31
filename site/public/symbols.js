// Icons in the spirit of the system symbols the app uses.

const drawn = (color, inner, width = 2) =>
  `<svg class="${color}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="${width}"` +
  ` stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${inner}</svg>`;
const disc = (color, sign) =>
  drawn(color, `<circle cx="12" cy="12" r="10" fill="currentColor" stroke="none"/><path d="${sign}" stroke="Canvas"/>`);
export const SYMBOLS = {
  merge: drawn(
    'merge',
    '<circle cx="7" cy="5.5" r="2.3"/><circle cx="7" cy="18.5" r="2.3"/><circle cx="17.5" cy="13.5" r="2.3"/>' +
      '<path d="M7 8v8M7 8c.6 3.4 3.8 5.3 8.2 5.5"/>',
  ),
  pull: drawn(
    'good',
    '<circle cx="6.5" cy="5.5" r="2.3"/><circle cx="6.5" cy="18.5" r="2.3"/><circle cx="17.5" cy="18.5" r="2.3"/>' +
      '<path d="M6.5 8v8M17.5 16V9.5a3 3 0 0 0-3-3H11M13.2 4l-2.5 2.5L13.2 9"/>',
  ),
  commit: drawn('quiet', '<circle cx="12" cy="12" r="9"/><path d="M12 16.5v-9M8.5 11 12 7.5l3.5 3.5"/>'),
  passed: disc('good', 'm7.5 12.4 3 3 6-6.5'),
  failed: disc('bad', 'm8.7 8.7 6.6 6.6m0-6.6-6.6 6.6'),
  queued: disc('wait', 'M12 7v5l3 2'),
  running: drawn('run', '<circle cx="12" cy="12" r="9" stroke-dasharray="3 4"/>', 2.6),
  chevron: drawn('chevron', '<path d="m8 4 8 8-8 8"/>', 3.4),
  copy: drawn(
    '',
    '<rect x="9" y="9" width="11" height="11" rx="2.5"/>' +
      '<path d="M5.5 15A1.5 1.5 0 0 1 4 13.5v-8A1.5 1.5 0 0 1 5.5 4h8A1.5 1.5 0 0 1 15 5.5"/>',
  ),
  done: drawn('', '<path d="m5 12.5 4.5 4.5L19 7.5" pathLength="1"/>', 2.6),
  again: drawn('', '<path d="M20 12a8 8 0 1 1-2.5-5.8M20 3.5v4.5h-4.5"/>'),
  folder: drawn('', '<path d="M3 7.5a2 2 0 0 1 2-2h4l2 2.5h8a2 2 0 0 1 2 2V17a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/>'),
  bars: drawn('', '<path d="M4 20h16M7 16.5v-5M12 16.5v-11M17 16.5v-7.5"/>'),
  sliders: drawn('', '<path d="M4 7h9M17 7h3M4 17h3M11 17h9"/><circle cx="15" cy="7" r="2.2"/><circle cx="9" cy="17" r="2.2"/>'),
  ring:
    '<svg class="run" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="3.2" stroke-linecap="round" aria-hidden="true">' +
    '<circle cx="12" cy="12" r="9" opacity=".25"/><circle data-ring cx="12" cy="12" r="9" pathLength="100" transform="rotate(-90 12 12)"/></svg>',
  translate: drawn('quiet', '<path d="M3 6h11M8.5 3.500V6M12 6c-1 4.500-4 7.500-8 9M5.500 9c1.200 2.600 3.500 4.600 6.500 5.600M12.500 21l4.300-10 4.200 10M14 17.700h5.600"/>'),
  tortoise: drawn('', '<path d="M4 15.500a6.500 6.500 0 0 1 13 0zM17 14.500c.6-2.300 1.400-3.500 2.700-3.500 1.200 0 1.800.8 1.800 1.800 0 1.500-1.700 2.200-4.500 2.700M6 15.500V18M15 15.500V18"/>'),
  hare: drawn('', '<path d="M12.500 10.500 8 3.500M14.500 10 12.500 3M4.500 19h11.500M6 19c-1.500-5 1.500-8.500 6.500-8.500h2.500c3 0 5 1.500 5 3.500 0 1.500-1.200 2.200-3 2.200L16 19"/>'),
  pause: '<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><rect x="5.500" y="4.500" width="4.500" height="15" rx="1.500"/><rect x="14" y="4.500" width="4.500" height="15" rx="1.500"/></svg>',
  play: '<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M7 5.700v12.600c0 1 1.100 1.600 2 1.100l10.300-6.300a1.300 1.300 0 0 0 0-2.200L9 4.600c-.9-.5-2 .1-2 1.100z"/></svg>',
  heat: drawn('bad', '<path d="M9 13.800V5.500a3 3 0 0 1 6 0v8.300a5 5 0 1 1-6 0zM12 8.500v8"/><circle cx="12" cy="17.500" r="1.400" fill="currentColor"/>'),
  tests: drawn('quiet', '<path d="m3.500 7 1.500 1.500L8 5.500M3.500 16.500 5 18l3-3M12 7h8.500M12 16.500h8.500"/>'),
  server: drawn('quiet', '<circle cx="12" cy="12" r="8.500"/><path d="M3.500 12h17M12 3.500c5 5 5 12 0 17c-5-5-5-12 0-17z"/>'),
  phone: drawn('quiet', '<rect x="7" y="3" width="10" height="18" rx="2.500"/><path d="M11 18h2"/>'),
  terminal: drawn('quiet', '<rect x="3" y="4.500" width="18" height="15" rx="3"/><path d="m7 9.500 3 2.500-3 2.500M12.500 15H16"/>'),
  more: drawn('quiet', '<path d="M5.500 12h.01M12 12h.01M18.500 12h.01"/>', 3),
  apple: '<svg class="quiet" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M12.300 7.200c1.300 0 2.300-.9 4-.9 2.400 0 4.200 2 4.200 5.300 0 4.400-2.800 9.400-5.500 9.400-1.100 0-1.700-.6-2.900-.6s-1.900.6-2.900.6C6.400 21 3.500 16 3.500 11.700c0-3.400 1.900-5.400 4.300-5.400 1.700 0 2.900.9 4.500.9zM12 5.700c-.1-2 1.400-3.700 3.400-3.900.2 2.100-1.400 3.800-3.400 3.900z"/></svg>',
  // GitHub's own mark, untouched, from its Octicons.
  github: '<svg class="mark" viewBox="0 0 16 16" fill="currentColor" aria-hidden="true"><path d="M6.766 11.328c-2.063-.25-3.516-1.734-3.516-3.656 0-.781.281-1.625.75-2.188-.203-.515-.172-1.609.063-2.062.625-.078 1.468.25 1.968.703.594-.187 1.219-.281 1.985-.281.765 0 1.39.094 1.953.265.484-.437 1.344-.765 1.969-.687.218.422.25 1.515.046 2.047.5.593.766 1.39.766 2.203 0 1.922-1.453 3.375-3.547 3.64.531.344.89 1.094.89 1.954v1.625c0 .468.391.734.86.547C13.781 14.359 16 11.53 16 8.03 16 3.61 12.406 0 7.984 0 3.563 0 0 3.61 0 8.031a7.88 7.88 0 0 0 5.172 7.422c.422.156.828-.125.828-.547v-1.25c-.219.094-.5.156-.75.156-1.031 0-1.64-.562-2.078-1.609-.172-.422-.36-.672-.719-.719-.187-.015-.25-.093-.25-.187 0-.188.313-.328.625-.328.453 0 .844.281 1.25.86.313.452.64.655 1.031.655s.641-.14 1-.5c.266-.265.47-.5.657-.656"/></svg>',
};
