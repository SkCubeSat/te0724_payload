# XC7Z010 full-frame memory revision

Extract beside full_snn in te0724_snn_bringup. Use a shell with Vivado 2024.2 settings sourced.

    bash full_snn_bram/estimate.sh full_snn/frame_1a_zgcka
    python3 full_snn_bram/run.py small
    python3 full_snn_bram/run.py frame

The first command uses the existing three generated weight packages. If the original part is absent from the report, enter the exact device returned by get_property PART [current_project] in Vivado. The script also accepts that part as a second argument. Every synthesis creates a fresh synth_* directory. Review the printed utilization rows and hierarchy.rpt. If the old run is gone, generate a new package directory with python3 full_snn_bram/run.py frame --check-only and supply its printed path to estimate.sh.

The separate simulation runner uses the original training and reference directories, compiles the replacement engine, and links the XPM simulation library. It checks corner and A-B-A first when run with "small". The frame target checks all scores and then compares every mask byte to the reference.

Each large buffer has an explicit single-port XPM block RAM with one clock of read latency and no write-through. Word addresses are multiplexed before the memory port. The controller still clears both membranes and scores sequentially. The bias sweep initializes the spike counts on every tick. All input bytes must be loaded before start. This revision has the same frame_engine entity as the original. Use one revision per build. The scripts work outside the board project.

The tile-count guard is a coarse check for missing memories and overcapacity. Review the full table including LUT as Memory. Only a routed board build with clock constraints can demonstrate physical fit and timing.
