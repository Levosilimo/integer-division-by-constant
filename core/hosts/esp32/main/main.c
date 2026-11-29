
#include "freertos/FreeRTOS.h"
#include "freertos/task.h"

#include "refbench.h"

#ifndef RB_ONLY_BLOCKS
#define RB_ONLY_BLOCKS
#endif
#define RB_STR_(x) #x
#define RB_STR(x) RB_STR_(x)
#define RB_ONLY_BLOCKS_STR RB_STR(RB_ONLY_BLOCKS)

void app_main(void)
{
 struct rb_opts opts = {1, NULL, NULL, RB_ONLY_BLOCKS_STR};

 int rc = rb_run(&opts);
 rb_flush();
 printf("# exit=%d\n", rc);

 for (;;) vTaskDelay(pdMS_TO_TICKS(1000));
}
