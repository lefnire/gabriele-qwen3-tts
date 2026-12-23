/* rep_penalty_test.c - the repetition penalty counts a token once, however often it occurred.
 *
 * Expected scores are transformers' RepetitionPenaltyLogitsProcessor(1.05) on 10.0 and -10.0,
 * which is what the official qwen_tts generation uses. */
#include "qwen_tts.h"

#include <math.h>
#include <stdio.h>

extern int qwen_tts_sample(float *logits, int vocab_size, float temp, int top_k, float top_p,
                           float rep_penalty, int *prev_tokens, int n_prev);

int main(void) {
    static const int counts[] = {1, 5, 20, 60};
    int failures = 0;
    for (int c = 0; c < 4; c++) {
        int prev[121], n = 0;
        for (int i = 0; i < counts[c]; i++) { prev[n++] = 3; prev[n++] = 5; }
        prev[n++] = 99;                                   /* out of range: ignored */
        float logits[8] = {0, 0, 0, 10.0f, 0, -10.0f, 0, 0};
        qwen_tts_sample(logits, 8, 0.0f, 0, 1.0f, 1.05f, prev, n);   /* greedy keeps the scores */
        int ok = fabsf(logits[3] - 9.5238f) < 1e-3f && fabsf(logits[5] + 10.5f) < 1e-3f;
        printf("%s: seen %2dx: 10 -> %.3f (want 9.524), -10 -> %.3f (want -10.500)\n",
               ok ? "PASS" : "FAIL", counts[c], logits[3], logits[5]);
        failures += !ok;
    }
    return failures != 0;
}
