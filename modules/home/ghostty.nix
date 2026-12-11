{
  programs.ghostty = {
    enable = true;
    enableFishIntegration = true;
    settings = {
      mouse-scroll-multiplier = 0.5;
      shell-integration-features = "ssh-terminfo,ssh-env";
      # Vendored from https://github.com/hackrdotsh/ghostty-shaders
      # (rev 6b3e4d1c88e62989e5fa626a9fa59b4a8664ce6f), CC BY-NC-SA 4.0.
      custom-shader = [
        "${./shaders/in-game-crt.glsl}"
        "${./shaders/in-game-crt-cursor.glsl}"
      ];
    };
  };
}
