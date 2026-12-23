/* seed_test.c - a request's seed: neighbours are independent, and a saved state resumes. */
#include "qwen_tts.h"

#include <math.h>
#include <stdio.h>

extern void qwen_set_seed(uint32_t seed);
extern uint32_t qwen_get_seed(void);
extern uint32_t qwen_seed_state(uint32_t seed);
extern int qwen_tts_sample(float *logits, int vocab_size, float temp, int top_k, float top_p,
                           float rep_penalty, int *prev_tokens, int n_prev);

enum { VOCAB = 1000, SEEDS = 1000 };

/* One draw from a uniform distribution, as a fraction of the vocabulary. */
static double draw(void) {
    float logits[VOCAB] = {0};
    return qwen_tts_sample(logits, VOCAB, 1.0f, 0, 1.0f, 1.0f, NULL, 0) / (double)VOCAB;
}

int main(void) {
    int failures = 0;

    /* Mean distance between the first draws of seeds s and s+2: 1/3 if they are independent. */
    double sum = 0;
    for (uint32_t s = 0; s < SEEDS; s++) {
        qwen_set_seed(qwen_seed_state(s));     double a = draw();
        qwen_set_seed(qwen_seed_state(s + 2)); double b = draw();
        sum += fabs(a - b);
    }
    double mean = sum / SEEDS;
    int ok = mean > 0.30 && mean < 0.37;
    printf("%s: seeds two apart differ by %.3f on average in the first draw (independent: 0.333)\n",
           ok ? "PASS" : "FAIL", mean);
    failures += !ok;

    /* The batched server saves and restores the state around every frame of every slot. */
    double straight[8];
    qwen_set_seed(qwen_seed_state(42));
    for (int i = 0; i < 8; i++) straight[i] = draw();
    uint32_t state = qwen_seed_state(42);
    ok = 1;
    for (int i = 0; i < 8; i++) {
        qwen_set_seed(state);
        ok &= draw() == straight[i];
        state = qwen_get_seed();
    }
    printf("%s: a sequence interrupted at every draw continues unchanged\n", ok ? "PASS" : "FAIL");
    failures += !ok;

    return failures != 0;
}
