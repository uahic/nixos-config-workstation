{
  config,
  pkgs,
  ...
}: let
  # GPU 0 by PCI address, since nvidia-smi/CUDA indices can change order.
  gpu0 = "00000000:0B:00.0";
  gpu0PowerLimit = 280; # watts, card allows 100-365, default 350
in {
  hardware.nvidia = {
    modesetting.enable = true;
    powerManagement.enable = true;
    powerManagement.finegrained = false;
    open = false;
    nvidiaSettings = true;
    package = config.boot.kernelPackages.nvidiaPackages.stable;
    # Keeps the driver state (incl. power limit) alive while no client is attached.
    nvidiaPersistenced = true;
  };

  # Power limit is driver state, so it is lost after suspend/hibernate
  # (the cards are powered off and re-unlocked by gpu_unlock). Pulled in by
  # nvidia-resume.service to reapply it after every resume.
  systemd.services.nvidia-power-limit = {
    description = "Set NVIDIA GPU 0 power limit";
    wantedBy = ["multi-user.target" "nvidia-resume.service"];
    after = ["systemd-modules-load.service" "nvidia-persistenced.service" "nvidia-resume.service"];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${config.hardware.nvidia.package.bin}/bin/nvidia-smi -i ${gpu0} -pl ${toString gpu0PowerLimit}";
    };
  };

  hardware.graphics = {
    enable = true;
    enable32Bit = true;
  };
}
