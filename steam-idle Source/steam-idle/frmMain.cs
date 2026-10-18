﻿using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Data;
using System.Drawing;
using System.Linq;
using System.Text;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace steam_idle
{
    public partial class frmMain : Form
    {
        public frmMain(long appid)
        {
            InitializeComponent();

            // This helper window is launched hidden, so its game header is purely
            // cosmetic.  Keep Steam idling independent from Steam CDN failures
            // such as missing images, gateway errors, and network timeouts.
        }

        private void frmMain_Load(object sender, EventArgs e)
        {

        }
    }
}
