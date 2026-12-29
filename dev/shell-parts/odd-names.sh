# sourced by dev/shell-test.sh (or alone: sh dev/check.sh shell=odd-names)
# ---- a file named with # or ? still shows: "file://" + path cut the name at
#      the # (a URL's fragment) or ? (its query) - the picture never loaded.
#      Every path becomes a URL through FilePaths.fileUrl.
ON=/tmp/odd-names; rm -rf $ON; mkdir -p $ON
was=$(q "['wallpaperSetting']"); was_l=$(q "['wallpaperLightSetting']"); was_d=$(q "['wallpaperDarkSetting']")
for name in "beach #2.png" "what?.png" "my picture.png"; do
    magick -size 64x64 xc:'#00ff00' "$ON/$name"
    ipc closeAll; ipc wallpaperUse "$ON/$name" "" ""
    sleep 3; shot "odd-name-wallpaper" 0.5
    px=$(magick "$SHOTS/odd-name-wallpaper.png" -format '%[fx:int(255*p{960,620}.r)],%[fx:int(255*p{960,620}.g)],%[fx:int(255*p{960,620}.b)]' info: 2>&1)
    tag=$(printf '%s' "$name" | tr -c 'a-z0-9' '-' | sed 's/-*$//')
    echo "  $name: $px"
    case "$px" in
        [0-9],2[0-9][0-9],[0-9]|[0-9][0-9],2[0-9][0-9],[0-9]|[0-9],2[0-9][0-9],[0-9][0-9]|[0-9][0-9],2[0-9][0-9],[0-9][0-9]|[0-9],1[5-9][0-9],[0-9]*|[0-9][0-9],1[5-9][0-9],[0-9]*)
            result odd-name-wallpaper-$tag PASS "$px" ;;
        *) result odd-name-wallpaper-$tag FAIL "the screen behind is $px, not the green picture" ;;
    esac
done
ipc wallpaperUse "$was" "$was_l" "$was_d"
