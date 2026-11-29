import { Icon } from "./Icon";

// The hero laptop, drawn entirely in HTML and CSS. It is an illustration,
// not a capture of the app, and the caption says so.
export default function HeroDevice() {
  return (
    <figure className="device" aria-labelledby="device-caption">
      <div className="device-lid">
        <div className="device-screen">
          <div className="wallpaper" aria-hidden="true">
            <span className="wp-blob wp-a" />
            <span className="wp-blob wp-b" />
            <span className="wp-blob wp-c" />
          </div>

          <div className="menubar" aria-hidden="true">
            <div className="mb-left">
              <span className="mb-logo" />
              <span className="mb-item w5" />
              <span className="mb-item w3" />
              <span className="mb-item w3" />
              <span className="mb-item w4" />
            </div>
            <div className="mb-right">
              <Icon name="wifi" size="1em" />
              <Icon name="battery" size="1.1em" />
              <span>Sun 9:41</span>
            </div>
          </div>

          <div className="desk-window" aria-hidden="true">
            <div className="dw-bar">
              <i />
              <i />
              <i />
            </div>
            <div className="dw-body">
              <span className="dw-line w80" />
              <span className="dw-line w60" />
              <span className="dw-line w70" />
              <span className="dw-line w40" />
            </div>
          </div>

          <div className="np hero-np" aria-hidden="true">
            <div className="np-content">
              <div className="np-music">
                <div className="art art-midnight">
                  <span className="art-ring" />
                </div>
                <div className="np-track">
                  <div className="np-head">
                    <div>
                      <div className="np-title">Midnight Static</div>
                      <div className="np-artist">Neon Harbor</div>
                    </div>
                    <div className="eq">
                      <i />
                      <i />
                      <i />
                      <i />
                    </div>
                  </div>
                  <div className="np-progress">
                    <span>1:12</span>
                    <div className="np-bar">
                      <i />
                    </div>
                    <span>3:48</span>
                  </div>
                  <div className="np-controls">
                    <Icon name="prev" size="1.1em" />
                    <span className="np-play">
                      <Icon name="pause" size="1.1em" />
                    </span>
                    <Icon name="next" size="1.1em" />
                  </div>
                </div>
              </div>

              <div className="np-side">
                <div className="np-tile np-weather">
                  <Icon name="cloudSun" size="1.9em" strokeWidth={1.6} className="np-wx-icon" />
                  <div className="np-temp">72°</div>
                  <div>
                    <div className="np-dim">Partly cloudy</div>
                    <div className="np-dim small">H 78° L 61°</div>
                  </div>
                </div>
                <div className="np-tile np-cal">
                  <div className="np-label">Up next</div>
                  <div className="np-event">
                    <i />
                    <div>
                      <div>Design review</div>
                      <div className="np-dim small">2:30 to 3:00 PM</div>
                    </div>
                  </div>
                </div>
              </div>
            </div>
          </div>
        </div>
      </div>
      <div className="device-base" aria-hidden="true" />
      <figcaption id="device-caption">
        Illustration of the open notch panel: now playing, weather and your next event.
      </figcaption>
    </figure>
  );
}
