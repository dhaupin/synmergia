## Inert autoload placeholder for the production mesh-shard boot profile
## (T151-SYN-16B6T round 10). The full game project lists 114 autoloads, but
## the mesh transport path only uses the real GameLog, CoordinatorService,
## GameConfig, AppFirewall and NetworkManager autoloads. This Node keeps the
## remaining autoload names present so production transport scripts still
## compile, without loading the client/gameplay/data services they belong to.
extends Node
