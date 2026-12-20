#!/bin/bash
# Part 1 capability capture. Run ON a rig node. Prints raw output only.
export PATH=/opt/amazon/efa/bin:/opt/fabtests/bin:$PATH
T=$(curl -s -X PUT http://169.254.169.254/latest/api/token -H "X-aws-ec2-metadata-token-ttl-seconds: 60")
md() { curl -s -H "X-aws-ec2-metadata-token: $T" "http://169.254.169.254/latest/meta-data/$1"; }
sec() { echo; echo "===== $* ====="; }

sec "instance";  echo "type=$(md instance-type) az=$(md placement/availability-zone) placement_group=$(md placement/group-name)"
sec "os";        . /etc/os-release; echo "$PRETTY_NAME"; uname -r
sec "efa installer"; cat /opt/amazon/efa_installed_packages 2>/dev/null | head -20
sec "fi_info --version"; fi_info --version
sec "modinfo efa"; modinfo efa | grep -E "^(filename|version|srcversion|vermagic):"
sec "lsmod efa";  lsmod | grep -E "^efa|ib_core|ib_uverbs"
sec "ls -l /dev/infiniband"; ls -l /dev/infiniband/
sec "ibv_devinfo -v"; ibv_devinfo -v
sec "fi_info -p efa (summary)"; fi_info -p efa
sec "fi_info -p efa -v | caps/provider/domain/fabric"; fi_info -p efa -v | grep -E "caps:|provider:|domain:|fabric:|type:|max_msg_size|max_order|msg_order|comp_order|mr_mode|inject_size"
sec "fi_info -p efa -t FI_EP_RDM -c FI_RMA"; fi_info -p efa -t FI_EP_RDM -c FI_RMA 2>&1
sec "fi_info -p efa -t FI_EP_RDM -c FI_TAGGED"; fi_info -p efa -t FI_EP_RDM -c FI_TAGGED 2>&1
sec "fi_info -p efa -v (full)"; fi_info -p efa -v
