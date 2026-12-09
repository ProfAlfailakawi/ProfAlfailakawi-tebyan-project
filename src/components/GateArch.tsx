import React from "react";
import type { GateMotif } from "../constants/serviceIdentity";

/* The arch head of a service door («رواق الأبواب»): the brand's mihrab outline
   filled with the service's own geometric motif. Pure SVG, no images. */

function motifPath(kind: GateMotif) {
  switch (kind) {
    case "star8":
      return <path d="M10 2 L12.4 7.6 L18 10 L12.4 12.4 L10 18 L7.6 12.4 L2 10 L7.6 7.6 Z" fill="currentColor" opacity=".5" />;
    case "lattice":
      return <path d="M0 10 L10 0 L20 10 L10 20 Z" fill="none" stroke="currentColor" strokeWidth="1" opacity=".55" />;
    case "waves":
      return <path d="M0 12 Q5 6 10 12 T20 12" fill="none" stroke="currentColor" strokeWidth="1.2" opacity=".55" />;
    case "rays":
      return <path d="M10 10 L10 0 M10 10 L20 10 M10 10 L3 3 M10 10 L17 3" stroke="currentColor" strokeWidth=".9" opacity=".45" />;
    case "dots":
      return <circle cx="10" cy="10" r="2" fill="currentColor" opacity=".5" />;
    case "chevron":
      return <path d="M0 14 L10 6 L20 14" fill="none" stroke="currentColor" strokeWidth="1.3" opacity=".5" />;
    case "rings":
      return <circle cx="10" cy="10" r="6" fill="none" stroke="currentColor" strokeWidth="1" opacity=".5" />;
    case "grid":
      return <path d="M0 0 H20 M0 0 V20" stroke="currentColor" strokeWidth=".9" opacity=".45" />;
    case "arches":
      return <path d="M3 20 V11 A7 7 0 0 1 17 11 V20" fill="none" stroke="currentColor" strokeWidth="1" opacity=".5" />;
    case "leaf":
      return <path d="M4 16 C4 8 10 4 16 4 C16 10 12 16 4 16 Z" fill="currentColor" opacity=".38" />;
  }
}

/* The card itself is arch-topped (CSS); inside it, the inner arch is the doorway light. */
const INNER = "M30 80 V50 C30 34 43 22 60 21 C77 22 90 34 90 50 V80";

export const GateArch: React.FC<{ kind: GateMotif; id: string; icon: React.ElementType }> = ({ kind, id, icon: Icon }) => {
  const pid = `tgd-${id}`;
  return (
    <span className="tg-door__head" aria-hidden="true">
      <svg className="tg-door__art" viewBox="0 0 120 80" focusable="false">
        <defs>
          <pattern id={pid} width="20" height="20" patternUnits="userSpaceOnUse">{motifPath(kind)}</pattern>
        </defs>
        <rect width="120" height="80" className="tg-door__fill" />
        <rect width="120" height="80" fill={`url(#${pid})`} className="tg-door__pattern" />
        <path d={INNER} className="tg-door__light" />
      </svg>
      <span className="tg-door__key"><Icon strokeWidth={1.7} /></span>
    </span>
  );
};

export default GateArch;
