/* Ask the libfabric efa provider whether RMA/atomics are emulated or hardware-assisted. */
#include <stdio.h>
#include <stdbool.h>
#include <string.h>
#include <rdma/fabric.h>
#include <rdma/fi_endpoint.h>
#include <rdma/fi_domain.h>
#include <rdma/fi_cm.h>
#include <rdma/fi_ext.h>
#define CK(x) do { int r_ = (x); if (r_) { fprintf(stderr, "%s failed: %s\n", #x, fi_strerror(-r_)); return 1; } } while (0)
int main(void) {
    struct fi_info *hints = fi_allocinfo(), *info;
    struct fid_fabric *fab; struct fid_domain *dom; struct fid_ep *ep;
    struct fid_av *av; struct fid_cq *cq;
    hints->fabric_attr->prov_name = strdup("efa");
    hints->fabric_attr->name = strdup("efa");
    hints->ep_attr->type = FI_EP_RDM;
    hints->caps = FI_MSG | FI_TAGGED | FI_RMA | FI_READ | FI_WRITE | FI_REMOTE_READ | FI_REMOTE_WRITE;
    hints->domain_attr->mr_mode = FI_MR_LOCAL | FI_MR_VIRT_ADDR | FI_MR_ALLOCATED | FI_MR_PROV_KEY;
    CK(fi_getinfo(FI_VERSION(2, 0), NULL, NULL, 0, hints, &info));
    printf("fabric=%s domain=%s\n", info->fabric_attr->name, info->domain_attr->name);
    CK(fi_fabric(info->fabric_attr, &fab, NULL));
    CK(fi_domain(fab, info, &dom, NULL));
    struct fi_av_attr ava = { .type = FI_AV_TABLE };
    struct fi_cq_attr cqa = { .format = FI_CQ_FORMAT_DATA };
    CK(fi_av_open(dom, &ava, &av, NULL));
    CK(fi_cq_open(dom, &cqa, &cq, NULL));
    CK(fi_endpoint(dom, info, &ep, NULL));
    CK(fi_ep_bind(ep, &av->fid, 0));
    CK(fi_ep_bind(ep, &cq->fid, FI_TRANSMIT | FI_RECV));
    CK(fi_enable(ep));
    struct { int opt; const char *name; } q[] = {
        { FI_OPT_EFA_EMULATED_READ, "emulated_read" },
        { FI_OPT_EFA_EMULATED_WRITE, "emulated_write" },
        { FI_OPT_EFA_EMULATED_ATOMICS, "emulated_atomics" },
    };
    for (unsigned i = 0; i < sizeof q / sizeof q[0]; i++) {
        bool v = false; size_t len = sizeof v;
        int r = fi_getopt(&ep->fid, FI_OPT_ENDPOINT, q[i].opt, &v, &len);
        if (r) printf("%s: getopt error %s\n", q[i].name, fi_strerror(-r));
        else printf("%s: %s\n", q[i].name, v ? "true (software emulation)" : "false (hardware-assisted)");
    }
    fi_close(&ep->fid); fi_close(&cq->fid); fi_close(&av->fid); fi_close(&dom->fid); fi_close(&fab->fid);
    fi_freeinfo(info); fi_freeinfo(hints);
    return 0;
}
