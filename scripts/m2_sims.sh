cd /c/GIT_REPS/PROJECTS/PRIVATE/FPGA
I=D:/WORK/FPGA/ise
mkdir -p $I/sim/m2 $I/sim/m2v $I/sim/m2r $I/sim/m2h $I/sim/m2s $I/sim/m2p $I/sim/m2d $I/sim/m2w $I/sim/m2k $I/sim/m2sq $I/sim/m2wd $I/sim/m2sqd
cp rtl/m2/*.v sim/m2/*.v rtl/video/video_timing.v rtl/mandel/mandel_core.v rtl/mandel/mul35s.v $I/src/m2/
python sim/m2/gen_vectors.py $I/sim/m2/vec.txt && python sim/m2/gen_vstage.py $I/sim/m2v && python sim/m2/gen_rowseq.py $I/sim/m2r && python sim/m2/gen_hstage.py $I/sim/m2h && python sim/m2/gen_resample.py $I/sim/m2s && python scripts/m2_pal.py $I/sim/m2p/pal.hex $I/sim/m2p/vec.txt && cp $I/sim/m2p/pal.hex $I/sim/m2w/ && python scripts/m2_tables.py $I/sim/m2w && python sim/m2/gen_view.py $I/sim/m2w && cp $I/sim/m2p/pal.hex $I/sim/m2wd/ && python scripts/m2_tables.py $I/sim/m2wd 1680 1050 && python sim/m2/gen_view.py $I/sim/m2wd 1680 1050 && python scripts/m2_tables.py $I/sim/m2sqd 1680 1050 && python scripts/m2_tables.py $I/sim/m2sq && python sim/m2/gen_keyfill.py $I/sim/m2k && python scripts/m2_smooth.py $I/sim/m2k/smooth.hex || exit 1
ssh -p 2222 -i ~/.ssh/id_rsa -o HostKeyAlgorithms=+ssh-rsa -o PubkeyAcceptedAlgorithms=+ssh-rsa -o UserKnownHostsFile=$I/known_hosts -n ise@localhost 'cd ~/fpga_work
run() { d=$1; t=$2; shift 2; s=""; for m in "$@"; do s="$s src/m2/$m.v"; done; timeout 240 bash src/isim_run.sh sim/$d $t $s src/m2/$t.v > sim/$d/run.log 2>&1; rc=$?; grep -E "PASS|FAIL|MISM|ERR" sim/$d/run.log || { echo "NO RESULT $t exit $rc"; tail -5 sim/$d/run.log; }; }
run m2 tb_m2_filter m2_foot m2_hsum
run m2v tb_m2_vstage m2_vstage
run m2r tb_m2_rowseq m2_rowseq
run m2h tb_m2_hstage m2_hstage m2_foot m2_hsum
run m2p tb_m2_palette m2_palette
run m2d tb_m2_rowread m2_rowread
run m2k tb_m2_keyfill m2_keyfill mandel_core mul35s
run m2k tb_m2_wload m2_wload
run m2k tb_m2_wport m2_wport
run m2k tb_m2_render m2_render m2_wport mandel_core mul35s
run m2sq tb_m2_seq m2_seq
cp src/m2/tb_m2_seq.v src/m2/tb_seq_body.v; run m2sq tb_m2_seq32 m2_seq tb_seq_body
run m2sqd tb_m2_seq_dz22 m2_seq tb_seq_body
run m2w tb_m2_view m2_view video_timing m2_rowread m2_palette m2_resample m2_rowseq m2_vstage m2_hstage m2_foot m2_hsum
cp src/m2/tb_m2_view.v src/m2/tb_view_body.v; run m2wd tb_m2_view_dz22 m2_view video_timing m2_rowread m2_palette m2_resample m2_rowseq m2_vstage m2_hstage m2_foot m2_hsum tb_view_body
run m2s tb_m2_resample m2_resample m2_rowseq m2_vstage m2_hstage m2_foot m2_hsum'
