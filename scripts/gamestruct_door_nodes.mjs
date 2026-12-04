// gamestruct_door_nodes.mjs - a CLI-loadable door adapter.
//
// `gamestruct mcp|audit --map-nodes <module>` takes a PATH (the CLI imports it
// by URL), so the package specifier needs one hop. This module is that hop and
// nothing else: the mapping stays the package's.
export { doorNodes } from 'gamestruct/adapters/synmergia';
