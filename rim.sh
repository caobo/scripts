#!/usr/bin/env dash
# A shell script for switching directories utilizing Rex session functionality.
# Ported from my tmux-sessionizer variant (inspired by ThePrimeagen's script).
# To use this script you need fzf, fd, jq, lsd, and Rex.
# =====================
# Author: Bo Cao
# Created date: May 17, 2024 (tmux version)
# Ported to Rex: December 7, 2026

# Import my goto list
gt_list="$HOME/.config/zsh/gt_list"

# Locate the rex CLI. Inside a Rex terminal it is already on PATH; outside
# Rex, fall back to the copy bundled with the app.
if command -v rex >/dev/null 2>&1; then
    rex_cmd="rex"
else
    rex_cmd="$HOME/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex"
fi

# Function to select a directory if not provided as an argument
select_directory() {
    # Search directories related to Code
    additional_list=$(
        fd "." \
            "$HOME/Documents/Code/C" \
            "$HOME/Documents/Code/rust" \
            "$HOME/Documents/Calculation/Python" \
            "$HOME/Documents/Calculation/Golang" \
            "$HOME/Documents/Calculation/CLang" \
            --min-depth 1 --max-depth 1 --type d
    )
    # Read directories from my goto list
    gt_dir=$(cat "$gt_list")
    # Read directories that are git repos
    git_dir=$(fd "^.git$" "$HOME/Documents/Code" --type d -HI --prune -0 | xargs -0 -P10 -n1 dirname)

    # Select a directory (Rex has no tmux popup, so plain fzf).
    # Blank entries are filtered out so empty lists produce no empty lines.
    selected=$(
        printf '%s\n%s\n%s\n' "$gt_dir" "$git_dir" "$additional_list" |
            awk 'NF' |
            fzf --preview 'lsd -a --color always --icon always {}' --preview-label "Dir preview" \
                --header "Go To Directory" --header-first --prompt "Go to >_ "
    )
}

# Print the session_id of the first session whose label is exactly $1
session_id_by_label() {
    "$rex_cmd" ls --json |
        jq -r --arg label "$1" '.sessions[] | select(.label == $label) | .session_id' |
        head -n 1
}

# Function for switching the Rex app to the desired session
switch_session() {
    win_id=$("$rex_cmd" window ls -s "$1" --json | jq -r '.windows[0].window_id // empty')
    app_client=$("$rex_cmd" client ls --json |
        jq -r '[.clients[] | select(.info.kind == "app")][0].client_id // empty')

    if [ -z "$app_client" ]; then
        echo "No Rex app is connected to the server; open Rex to view the session."
        exit 0
    fi
    if ! "$rex_cmd" -C "$app_client" do session.select \
        "session_id=$1" "window_id=$win_id" >/dev/null 2>&1; then
        echo "Session exists, but the app could not switch to it."
        echo "Enable Remote Control in Rex → Settings → General, then re-run."
        exit 1
    fi
}

main() {
    # Analyze the input argument
    if [ -n "$1" ]; then
        existing_id=$(session_id_by_label "$1")
        if [ -n "$existing_id" ]; then
            switch_session "$existing_id"
            exit 0
        fi
        if [ ! -d "$1" ]; then
            echo "Oops, $1 is not a valid directory nor existing session name."
            exit 0
        fi
        selected="$1"
    else
        select_directory
    fi

    # Check if there is a selected goto target.
    if [ -z "$selected" ]; then
        echo "Please specify a directory"
        exit 0
    fi

    selected_name=$(basename "$selected" | tr . _)

    # Rex sessions live in the server, so no "is tmux running" check is needed;
    # if the server is unreachable, rex exits 4 and we say so.
    if ! "$rex_cmd" ls --json >/dev/null 2>&1; then
        echo "Rex server is not reachable; is Rex.app running?"
        exit 1
    fi

    # If the session does not exist then create it, with the first terminal
    # starting in the selected directory and the tab labelled after it.
    session_id=$(session_id_by_label "$selected_name")
    if [ -z "$session_id" ]; then
        session_id=$("$rex_cmd" new "$selected_name" --cwd "$selected" \
            --window "$selected_name" --json | jq -r '.session_id')
    fi

    # Switching to the desired session
    switch_session "$session_id"

    exit 0
}

main "$@"
