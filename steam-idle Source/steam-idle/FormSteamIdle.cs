using System;
using System.Windows.Forms;

namespace steam_idle
{
    public partial class FormSteamIdle : Form
    {
        public FormSteamIdle()
        {
            InitializeComponent();
            // The launcher hides this window. Keep startup independent of Steam's artwork CDN.
        }

        private void FormSteamIdle_Load(object sender, EventArgs e)
        {

        }
    }
}
