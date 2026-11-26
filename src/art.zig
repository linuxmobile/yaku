//! Small vector marks drawn at screen density by nanoui's SVG renderer.
//! The caller supplies the theme color.

pub const logo =
    \\<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round">
    \\<path d="M5.5 8.5 12 5.5l6.5 3v7L12 18.5l-6.5-3z"/>
    \\<path d="M12 5.5v13M5.5 8.5 12 11.5l6.5-3"/>
    \\</svg>
;

/// Faint overlapping rings behind the panes, like light on glass.
pub const atmosphere =
    \\<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1120 780" preserveAspectRatio="xMidYMid slice">
    \\<g fill="none" stroke="currentColor" stroke-width="1.2">
    \\<circle cx="760" cy="110" r="250" opacity=".75"/>
    \\<circle cx="760" cy="110" r="340" opacity=".5"/>
    \\<circle cx="760" cy="110" r="445" opacity=".3"/>
    \\<path d="M225 720C360 570 470 525 625 525S955 545 1140 375" opacity=".65"/>
    \\<path d="M170 785C315 650 430 605 585 605S965 625 1190 465" opacity=".4"/>
    \\<path d="M620 -70C700 120 820 185 1140 185" opacity=".45"/>
    \\<circle cx="110" cy="70" r="185" opacity=".3"/>
    \\<circle cx="1090" cy="720" r="270" opacity=".28"/>
    \\</g>
    \\</svg>
;
