package cvpworld;

import java.lang.invoke.MethodHandles;
import java.lang.invoke.VarHandle;
import zombie.core.PerformanceSettings;

/** Public because ZombieBuddy inlines the exit hook into IsoCell. */
public final class ChunkRendering {
    private ChunkRendering() {}

    // Before 42.23 the renderer can change at runtime. Cache only the handle.
    // In 42.23 IsoCell.render always calls FBORenderCell.renderInternal.
    private static final VarHandle legacySwitch=findSwitch();
    private static VarHandle findSwitch() {
        try {
            return MethodHandles.publicLookup().findStaticVarHandle(
                PerformanceSettings.class,"fboRenderChunk",boolean.class);
        } catch(NoSuchFieldException removed) {
            return null;
        } catch(IllegalAccessException error) {
            throw new ExceptionInInitializerError(error);
        }
    }
    public static boolean enabled() {
        return legacySwitch==null || (boolean)legacySwitch.get();
    }
}
