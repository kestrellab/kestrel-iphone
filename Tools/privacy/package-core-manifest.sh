#!/bin/sh
# Run after -create-xcframework so cached slices also receive the current declaration.
set -eu
xcframework=${1:?Pass the packaged xcframework directory}
core=$(basename "$xcframework" .xcframework)
case "$core" in
    azahar_libretro|dolphin_libretro|flycast_libretro|melonds_libretro|mednafen_saturn_libretro|mesen_libretro|mesens_libretro|mgba_libretro|mupen64plus_next_libretro|mupen64plus_next_online_libretro|pcsx_rearmed_libretro|play_libretro|texel_vita_libretro|yabause_libretro|mame_libretro|libavutil|gearsystem_libretro|mednafen_pce_fast_libretro|mednafen_ngp_libretro|mednafen_wswan_libretro|handy_libretro|stella_libretro|mednafen_vb_libretro|geolith_libretro|virtualjaguar_libretro|prosystem_libretro|a5200_libretro|gearcoleco_libretro|freeintv_libretro|mednafen_pcfx_libretro|pokemini_libretro|bluemsx_libretro|vice_x64sc_libretro|puae_libretro|dosbox_pure_libretro|vecx_libretro|gw_libretro|mednafen_supergrafx_libretro|o2em_libretro|freechaf_libretro|potator_libretro|uzem_libretro|sameboy_libretro|sameduck_libretro|fake08_libretro|lutro_libretro|lowresnx_libretro|jaxe_libretro|emuscv_libretro|arduous_libretro|wasm4_libretro|vircon32_libretro|tic80_libretro|melondsds_libretro)
        manifest=ContainerFiles ;;
    libavcodec|libswresample)
        # Switch video decoding; neither packaged slice imports a required-reason API (libavutil uses fstat).
        exit 0 ;;
    armsx2_libretro|Cemu|ppsspp_libretro|MoltenVK)
        manifest=$core ;;
    clownmdemu_libretro)
        # Neither packaged slice imports a required-reason API.
        exit 0 ;;
    # The game-engine cores (Tools/build_core_engines.sh on cores/engines): they read and write game and save files.
    scummvm_libretro|prboom_libretro|tyrquake_libretro|ecwolf_libretro|nxengine_libretro|easyrpg_libretro)
        manifest=ContainerFiles ;;
    # The alternative cores (Tools/build_core_alternates.sh) and JollyCV: they read game, BIOS and save files.
    fceumm_libretro|nestopia_libretro|bsnes_libretro|gpsp_libretro|gambatte_libretro|swanstation_libretro|mednafen_psx_hw_libretro|desmume_libretro|geargrafx_libretro|mednafen_lynx_libretro|jollycv_libretro|blastem_libretro|pokedaisy_gbc_libretro)
        manifest=ContainerFiles ;;
    # Home computers, second set (Tools/build_core_computers2.sh).
    fuse_libretro|cap32_libretro|atari800_libretro|hatari_libretro|vice_xvic_libretro|vice_x128_libretro|vice_xplus4_libretro|vice_xpet_libretro|81_libretro|minivmac_libretro|x1_libretro|np2kai_libretro|applewin_libretro)
        manifest=ContainerFiles ;;
    # The Apple Watch app's cores (Tools/build_core_watch.sh): they read game and save files.
    watch_*_libretro)
        manifest=ContainerFiles ;;
    *)
        echo "Review privacy API usage for $core before packaging it." >&2
        exit 1 ;;
esac
for framework in "$xcframework"/*/"$core.framework"; do
    test -f "$framework/$core"
    cp "$(dirname "$0")/$manifest/PrivacyInfo.xcprivacy" "$framework/PrivacyInfo.xcprivacy"
done
