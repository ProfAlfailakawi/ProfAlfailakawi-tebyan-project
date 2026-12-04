/* Visual identity per service: one accent and one geometric motif each.
   Presentation only (colours/patterns); service ids come from serviceRegistry. */

export type GateMotif =
  | 'star8' | 'lattice' | 'waves' | 'rays' | 'dots' | 'chevron' | 'rings' | 'grid' | 'arches' | 'leaf';

export type ServiceIdentity = { accent: string; accentDark: string; motif: GateMotif };

const ID: Record<string, ServiceIdentity> = {
  ask:             { accent: '#35539a', accentDark: '#8fa8e0', motif: 'star8' },
  qawlfasl:        { accent: '#7a5710', accentDark: '#e0b45c', motif: 'arches' },
  oracle:          { accent: '#4b3f8a', accentDark: '#a99be6', motif: 'rings' },
  concepts:        { accent: '#2f6f6a', accentDark: '#7cc9bf', motif: 'lattice' },
  knowledgecenter: { accent: '#24607e', accentDark: '#7dbbe0', motif: 'grid' },
  mindmap:         { accent: '#6a3f86', accentDark: '#c59ae0', motif: 'dots' },
  truthmanuscript: { accent: '#7a1f33', accentDark: '#e08aa0', motif: 'lattice' },
  timemachine:     { accent: '#8a4d2e', accentDark: '#e3a27e', motif: 'rings' },
  knowledgegraph:  { accent: '#2d4478', accentDark: '#93abe4', motif: 'dots' },
  council:         { accent: '#5b4a2a', accentDark: '#d6b88a', motif: 'arches' },
  strategicarena:  { accent: '#a2433d', accentDark: '#ec958e', motif: 'chevron' },
  decisionroom:    { accent: '#1b2a52', accentDark: '#9fb4e8', motif: 'star8' },
  simulation:      { accent: '#3f6b55', accentDark: '#8fd1b0', motif: 'grid' },
  lab:             { accent: '#9a6a12', accentDark: '#efc36a', motif: 'rays' },
  creativelab:     { accent: '#a6603f', accentDark: '#f0a582', motif: 'rays' },
  ar:              { accent: '#1f6f8b', accentDark: '#79c7e2', motif: 'grid' },
  story:           { accent: '#7c4650', accentDark: '#e59aa8', motif: 'leaf' },
  roadmap:         { accent: '#4b6b42', accentDark: '#a5d394', motif: 'chevron' },
  quizzes:         { accent: '#5d4f7a', accentDark: '#b7a7e0', motif: 'lattice' },
  analytics:       { accent: '#2c5a73', accentDark: '#86c0de', motif: 'waves' },
  mylibrary:       { accent: '#6f5a2c', accentDark: '#dcc08a', motif: 'arches' },
  loyalty:         { accent: '#9a3e6a', accentDark: '#eb96bf', motif: 'star8' },
  contact:         { accent: '#465568', accentDark: '#a9b8cc', motif: 'waves' },
  growth:          { accent: '#2f7d55', accentDark: '#83d6a8', motif: 'leaf' },
  ripple:          { accent: '#24607e', accentDark: '#86c7e8', motif: 'waves' },
  rukni:           { accent: '#6e5b91', accentDark: '#c0aee6', motif: 'arches' },
};

const FALLBACK: ServiceIdentity = { accent: '#35539a', accentDark: '#8fa8e0', motif: 'star8' };

export function getServiceIdentity(id: string): ServiceIdentity {
  return ID[id] ?? FALLBACK;
}
