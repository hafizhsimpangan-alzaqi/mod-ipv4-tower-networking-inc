extends Node

const MOD_DIR := "AuthorName-RealWorldNetworking"
const LOG_NAME := "AuthorName-RealWorldNetworking:Main"

var mod_dir_path := ""
var extensions_dir_path := ""


func _init() -> void:
	ModLoaderLog.info("Initializing RealWorldNetworking mod...", LOG_NAME)
	mod_dir_path = ModLoaderMod.get_unpacked_dir().path_join(MOD_DIR)
	extensions_dir_path = mod_dir_path.path_join("extensions")
	_install_script_extensions()


func _ready() -> void:
	ModLoaderLog.info("RealWorldNetworking mod ready.", LOG_NAME)


func _install_script_extensions() -> void:
	# TODO(Phase 3): Map target game script paths before enabling extensions.
	# ModLoaderMod.install_script_extension(extensions_dir_path.path_join("packet_pipeline_ext.gd"))
	# ModLoaderMod.install_script_extension(extensions_dir_path.path_join("netsh_terminal_ext.gd"))
	# ModLoaderMod.install_script_extension(extensions_dir_path.path_join("save_manager_ext.gd"))
	ModLoaderLog.info("Script extension hooks prepared (pending game script discovery).", LOG_NAME)
